import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import '../data/import_service.dart';
import '../data/models.dart';
import '../engine/desktop_engine.dart';
import '../engine/engine_probe.dart';
import '../engine/node_verifier.dart';
import '../engine/vpn_bridge.dart';
import 'auto_probe_scheduler.dart';
import 'live_delay_sampler.dart';

/// 全局唯一的应用状态。界面只读它、只调它的方法，不直接碰原生和网络。
class AppState extends ChangeNotifier {
  AppState({
    VpnBridge? bridge,
    EngineProbe? probe,
    NwStoreBridge? store,
    ProbeRunner? probeRunner,
    DateTime Function()? clock,
    /// 平台判定可注入：测试里模拟手机路径，不必真的在安卓机上跑。
    bool Function()? isDesktop,
  }) : _bridge = bridge ?? VpnBridge(),
       _probe = probe ?? EngineProbe(),
       _store = store ?? NwStoreBridge(),
       _isDesktop = isDesktop ?? (() => Platform.isWindows) {
    _scheduler = AutoProbeScheduler(
      runner: probeRunner ?? _runProbeBatch,
      // 正在连（或正在连上来的过程）都不许起临时引擎：会顶掉正在用的引擎。
      isConnected: () => status.isRunning || connecting,
      clock: clock,
      onChanged: _onProbeChanged,
    );
  }

  final VpnBridge _bridge;
  final EngineProbe _probe;
  final NwStoreBridge _store;

  /// 是否按桌面引擎那套走（系统代理、独立内核进程）。测试可注入。
  final bool Function() _isDesktop;

  /// 自动实测的编排（选谁、什么时候测、结果写回），平台无关。
  late final AutoProbeScheduler _scheduler;

  /// 连接中「正在用的这条」的实时延迟（走引擎自己的控制口，不掐网）。
  late final LiveDelaySampler _liveDelay = LiveDelaySampler(
    sample: () => _probe.delay(),
    onDelay: _applyLiveDelay,
  );

  NwData data = NwData.empty();
  VpnStatus status = VpnStatus.idle;
  bool loaded = false;
  bool connecting = false;
  bool _recovering = false;
  final Set<String> _autoTried = <String>{};

  /// 用户点了连接：正在量的那一轮立刻收手（见 [connect]）。
  bool _probeAbort = false;

  /// 防止「打开应用自动实测」和「断开后补测」同时起两轮。
  bool _autoPending = false;

  /// 一次性提示，界面读完就清。
  String? notice;

  /// 自动实测的一句话状态（正在测 / 测完了），节点页直接显示。
  String? probeStatus;

  int? delayMs;
  ExitInfo exit = ExitInfo.unknown;
  int sessionBytes = 0;
  DateTime? _sessionStart;
  bool _sessionClean = true;

  Timer? _ticker;
  Timer? _saveTimer;
  StreamSubscription<int>? _traffic;
  bool _wasRunning = false;
  bool _disposed = false;

  bool get connected => status.isRunning;
  bool get busy => connecting || status.isBusy;

  NodeEntry? get currentNode => data.currentNode;

  Duration get connectedFor {
    if (!connected) return Duration.zero;
    final native = Duration(seconds: status.connectedSeconds);
    if (native.inSeconds > 0) return native;
    final start = _sessionStart;
    if (start == null) return Duration.zero;
    return DateTime.now().difference(start);
  }

  List<NodeEntry> get nodesByRecency {
    final list = [...data.nodes];
    // 都没用过的时候，按加入的先后排，不要按名字的编码顺序乱跳。
    final added = {
      for (var i = 0; i < data.nodes.length; i++) data.nodes[i].id: i,
    };
    list.sort((a, b) {
      // 正在用的节点永远排第一，剩下的按上次使用时间排，没用过的排最后。
      final aCurrent = a.id == data.currentNodeId;
      final bCurrent = b.id == data.currentNodeId;
      if (aCurrent != bCurrent) return aCurrent ? -1 : 1;
      final at = a.lastUsedAt?.millisecondsSinceEpoch ?? 0;
      final bt = b.lastUsedAt?.millisecondsSinceEpoch ?? 0;
      if (at != bt) return bt.compareTo(at);
      return (added[a.id] ?? 0).compareTo(added[b.id] ?? 0);
    });
    return list;
  }

  /// 按质量排：失效垫底，测过的快的在前，快的并列时带宽高的在前（评估 10 C-3）。
  List<NodeEntry> get nodesByQuality {
    final list = [...data.nodes];
    list.sort((a, b) {
      final aCurrent = a.id == data.currentNodeId;
      final bCurrent = b.id == data.currentNodeId;
      if (aCurrent != bCurrent) return aCurrent ? -1 : 1;
      final aDead = a.missing || a.lastResult == 'dead';
      final bDead = b.missing || b.lastResult == 'dead';
      if (aDead != bDead) return aDead ? 1 : -1;
      final ad = a.effectiveDelayMs;
      final bd = b.effectiveDelayMs;
      if (ad == null && bd == null) return 0;
      if (ad == null) return 1;
      if (bd == null) return -1;
      if (ad != bd) return ad.compareTo(bd);
      return (b.downloadKbps ?? 0).compareTo(a.downloadKbps ?? 0);
    });
    return list;
  }

  /// 实测结果出来后的精选清单：整体最快的 10 条 + 每个国家最快的 3 条
  /// （只算「能走通」的，去重；某国能走的不足 3 条就留几条算几条，不硬凑），
  /// 正在用的那条永远保留。这是「隐藏不是删除」：节点页随时可以翻回全量。
  List<NodeEntry> get curatedNodes {
    final usable = <NodeEntry>[
      for (final n in data.nodes)
        if (!n.missing && n.lastResult == 'ok' && n.effectiveDelayMs != null)
          n
    ]..sort(_curateCompare);

    // 按国家分好组（列表已按延迟升序），每组取前 3。
    final byRegion = <String, List<NodeEntry>>{};
    for (final n in usable) {
      byRegion.putIfAbsent(n.regionKey, () => <NodeEntry>[]).add(n);
    }

    final keep = <NodeEntry>{...usable.take(10)};
    for (final group in byRegion.values) {
      keep.addAll(group.take(3));
    }

    // 正在用的节点永远看得见，哪怕它不在「最快」里。
    final currentId = data.currentNodeId;
    if (currentId != null) {
      for (final n in data.nodes) {
        if (n.id == currentId) {
          keep.add(n);
          break;
        }
      }
    }
    return keep.toList()..sort(_curateCompare);
  }

  static int _curateCompare(NodeEntry a, NodeEntry b) {
    final ad = a.effectiveDelayMs;
    final bd = b.effectiveDelayMs;
    if (ad == null && bd == null) return 0;
    if (ad == null) return 1;
    if (bd == null) return -1;
    if (ad != bd) return ad.compareTo(bd);
    return (b.downloadKbps ?? 0).compareTo(a.downloadKbps ?? 0);
  }

  /// 节点详情里的「重新实测」：单节点引擎量延迟 + 带宽（评估 10 C-2/C-4）。
  /// 连接中不能跑（引擎互斥），提示用户断开后再来。
  Future<String> retestNode(String id) async {
    final node = data.nodes.where((n) => n.id == id).firstOrNull;
    if (node == null) return '节点不见了';
    if (busy || connected) return '断开连接后再实测';
    // 自动实测还在跑就先等它收尾，别两个临时引擎互相顶掉。
    if (_scheduler.running) await _scheduler.idle;
    final results = await verifyNodes(
      [node],
      whileProbing: (probe) async {
        node.downloadKbps = await probe.downloadKbps();
      },
    );
    final r = results[0];
    node.lastTestAt = DateTime.now();
    node.lastResult = (r == null || !r.ok) ? 'dead' : 'ok';
    node.pendingProbe = false;
    if (r != null && r.ok) {
      node.delayMs = r.delayMs;
      return '${r.delayMs} 毫秒${node.downloadKbps != null ? ' · ${node.downloadKbps} KB/s' : ''}';
    }
    return r == null ? '没测出来' : '测不通（${r.error}）';
  }

  List<int> get hourlyBytes => data.todayHourly();

  // ---- 拉取后自动实测 ----------------------------------------------------
  // 编排（测谁、什么时候测、结果写回、连接中让路）在 AutoProbeScheduler 里，
  // 平台无关；真正怎么起引擎由 _runProbeBatch → node_verifier → VpnBridge
  // 自己按平台分支（桌面 DesktopEngine / 手机 VpnService）。

  /// 一批节点刚入库（免费节点拉取、订阅导入/刷新）后调用：只测「没有结果」
  /// 或「结果已过 30 分钟」的那些。
  ///
  /// 连着的时候绝不为实测断开现有连接：这批先记成「待测」，断开后自动补测。
  /// 返回给界面看的一句话；没什么要测的给 null。
  Future<String?> autoProbeAfterImport(List<String> ids) async {
    if (ids.isEmpty) return null;
    final byId = {for (final node in data.nodes) node.id: node};
    final batch = <NodeEntry>[
      for (final id in ids)
        if (byId[id] != null) byId[id]!,
    ];
    final outcome = await _scheduler.schedule(batch);
    final line = _probeLine(outcome);
    if (_disposed) return line;
    probeStatus = line ?? probeStatus;
    _scheduleSave();
    _notify();
    return line;
  }

  /// 打开应用、回到节点页时调用：把清单里「还没测过、或者结果已经过期」的
  /// 节点自动测一遍，用户什么都不用点。
  ///
  /// 一轮上限 [AutoProbeScheduler.maxNodes]（200 条）、[maxDuration]（3 分钟），
  /// 测不完接着排下一轮（最多补两轮），剩下的留到下次。
  /// 连着的时候绝不掐网：先记成「待测」，断开后自动补。
  Future<void> autoProbePending() async {
    if (_disposed || !loaded || _autoPending) return;
    _autoPending = true;
    try {
      for (var round = 0; round < 3; round++) {
        // 连着的时候交给调度器去「记着」，这里不拦。
        if (_disposed || _probeAbort || connecting) return;
        final pending = _pendingProbeNodes();
        if (pending.isEmpty) return;
        final outcome = await _scheduler.schedule(pending);
        if (_disposed) return;
        probeStatus = _probeLine(outcome) ?? probeStatus;
        _scheduleSave();
        _notify();
        // 引擎这轮没起来（measured 0）就别连着再排，等下一次触发。
        if (outcome.deferred || !outcome.ran || outcome.measured == 0) return;
        if (outcome.waiting == 0) return;
        await Future<void>.delayed(const Duration(milliseconds: 600));
      }
    } finally {
      _autoPending = false;
    }
  }

  /// 清单里该测的：没结果的最优先，其次是最久没测的。
  List<NodeEntry> _pendingProbeNodes() {
    final list = <NodeEntry>[
      for (final node in data.nodes)
        if (_scheduler.needsProbe(node)) node,
    ];
    list.sort((a, b) {
      final ta = a.lastTestAt;
      final tb = b.lastTestAt;
      if (ta == null && tb == null) return 0;
      if (ta == null) return -1;
      if (tb == null) return 1;
      return ta.compareTo(tb);
    });
    return list;
  }

  /// 断开连接后补测之前因为「正在连着」攒下的那批（状态轮询与手动断开都会调）。
  Future<void> resumeDeferredProbe() async {
    if (_scheduler.hasDeferred) {
      final outcome = await _scheduler.onDisconnected();
      if (_disposed || outcome == null) return;
      probeStatus = _probeLine(outcome) ?? probeStatus;
      _scheduleSave();
      _notify();
      return;
    }
    // 没有攒下的批次，但清单里还有没测过/过期的：断开后顺手补上。
    unawaited(autoProbePending());
  }

  /// 批量实测的执行端。整批返回空 = 临时引擎没起来，这种情况下不判死。
  Future<List<NodeVerify?>> _runProbeBatch(List<NodeEntry> nodes) async {
    _probeAbort = false;
    probeStatus = '正在实测这 ${nodes.length} 条…';
    _notify();
    final results = await verifyNodes(
      nodes,
      shouldAbort: () => _probeAbort,
      onProgress: (message) {
        probeStatus = message;
        _notify();
      },
    );
    if (results.isEmpty) return const <NodeVerify?>[];
    return [for (var i = 0; i < nodes.length; i++) results[i]];
  }

  void _onProbeChanged() {
    if (_disposed) return;
    _scheduleSave();
    _notify();
  }

  /// 实测结果翻译成一句人话，界面不出现任何技术字段。
  String? _probeLine(AutoProbeOutcome outcome) {
    if (outcome.deferred) {
      return '新来的 ${outcome.waiting} 条先记着，断开连接后自动实测';
    }
    if (!outcome.ran) return null;
    if (outcome.measured == 0) {
      return outcome.waiting > 0 ? '这批这次没测成，过一会儿再试' : null;
    }
    final parts = <String>['实测了 ${outcome.measured} 条'];
    if (outcome.ok > 0) parts.add('${outcome.ok} 条能走通');
    if (outcome.dead > 0) parts.add('${outcome.dead} 条走不通，已收进失效里');
    final tail = outcome.waiting > 0 ? '，还有 ${outcome.waiting} 条排队中' : '';
    return '${parts.join('，')}$tail';
  }

  /// 国内网站直连、国外走节点。两个平台都支持：
  /// 电脑版由桌面引擎按 split/global 模式起内核，手机版把开关随连接意图交给
  /// VPN 服务，由内嵌引擎加 CN 直连规则。
  bool get smartSplit =>
      _isDesktop() ? DesktopEngine.instance.smartSplit : data.smartSplit;

  Future<void> setSmartSplit(bool value) async {
    if (smartSplit == value) return;
    final wasConnected = connected;
    if (_isDesktop()) {
      await DesktopEngine.instance.setSmartSplit(value);
    } else {
      data.smartSplit = value;
      _scheduleSave(immediate: true);
    }
    notice = value
        ? '已改成「国内直连」。重连一次才会按新方式走'
        : '已改成「全部都走节点」。重连一次才会按新方式走';
    _notify();
    if (wasConnected) {
      await disconnect();
      await connect();
    }
  }

  Future<void> init() async {
    if (_isDesktop()) {
      await DesktopEngine.instance.loadSettings();
      await DesktopEngine.instance.repairIfStale();
    }
    data = NwData.decode(await _store.read());
    loaded = true;
    _notify();
    status = await _bridge.status();
    if (status.isRunning) {
      _sessionStart = DateTime.now().subtract(Duration(seconds: status.connectedSeconds));
      _enterRunning();
    }
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    _notify();
    // 打开就把该测的测了：用户不用再一条条点「测速」。
    // 连着的时候只记着不掐网，断开后自动补。
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 1200), autoProbePending),
    );
    // 订阅过期就在前台悄悄刷一次（默认 6 小时）；失败只记状态，不打断使用。
    unawaited(refreshStaleSubscriptions());
  }

  Future<void> _tick() async {
    final next = await _bridge.status();
    final was = status;
    status = next;

    if (next.isRunning && !_wasRunning) {
      _enterRunning();
    } else if (!next.isRunning && _wasRunning) {
      _leaveRunning(clean: next.state == 'stopped' || next.state == 'released');
      // 之前因为连着而攒下的自动实测，断开后马上补上。
      unawaited(resumeDeferredProbe());
    }

    if (next.isRunning) {
      if (was != next) _notify();
    } else if (was != next) {
      _notify();
    }
  }

  void _enterRunning() {
    _wasRunning = true;
    connecting = false;
    _sessionStart ??= DateTime.now();
    _sessionClean = true;
    _probe.reset();
    exit = ExitInfo.unknown;
    // 这条节点在资源中心已经实测过就先显示那个数，6 秒后自动用真实值覆盖，
    // 免得刚连上首页的延迟一直是“—”，看着像没起作用。
    delayMs = currentNode?.delayMs;
    _listenTraffic();
    // 连接中的实时延迟走引擎自己的控制口（不另起引擎、不掐网）：
    // 起来先立刻量一次，节点行从「待测」变成数字，之后每 30 秒跟一次。
    unawaited(_liveDelay.start());
    // 控制口刚起来那一两秒可能还没就绪，首测落空时再补一次。
    Timer(const Duration(seconds: 2), () => unawaited(_liveDelay.sampleOnce()));
    Timer(const Duration(seconds: 4), _sampleExit);
    // 隧道起来了不等于线路通：9 秒还没测出延迟、也拿不到出口，就自动换下一条再试。
    Timer(const Duration(seconds: 9), _checkReachable);
    final node = currentNode;
    if (node != null) {
      node.lastUsedAt = DateTime.now();
      _scheduleSave();
    }
    _notify();
  }

  /// 连上了但线路不通：自动换到测过的、最快的几条再试（最多换两条，不无限试）；
  /// 一条可换的都没有，就直接告诉用户去实测免费节点。
  Future<void> _checkReachable() async {
    if (!connected || delayMs != null || exit.ip.isNotEmpty) return;
    try {
      await _autoSwitchOrExplain();
    } catch (e) {
      // 兜底本身出错也不能把用户晾在“已连接但其实不通”上。
      notice = _recoverHint();
      _notify();
    }
  }

  Future<void> _autoSwitchOrExplain() async {
    if (!_recovering) {
      final better = _fallbackNode();
      if (better != null) {
        _recovering = true;
        _autoTried.add(better.id);
        notice = '这条连不上，换「${better.name}」再试（${_autoTried.length + 1}/3）';
        _notify();
        // 引擎在跑就先走秒级切换（select 组），不行再退回重连。
        final switched = connected && await _fastSwitchTo(better);
        if (!switched) {
          selectNode(better.id);
          await disconnect();
          await connect();
        }
        _recovering = false;
        return;
      }
    }
    notice = _recoverHint();
    _notify();
  }

  /// 兜底提示：当前节点来自订阅且订阅久未刷新时，先建议刷新订阅；
  /// 否则引导去找免费节点（评估 13 D3）。
  String _recoverHint() {
    final node = currentNode;
    final sub = node == null
        ? null
        : data.subscriptions.where((s) => s.id == node.sourceId).firstOrNull;
    final t = sub?.lastFetchedAt;
    if (t != null && DateTime.now().difference(t) > const Duration(hours: 1)) {
      return '这条线路现在连不上。它的订阅超过一小时没刷新了，去「订阅」里刷一下再试';
    }
    return '这条线路现在连不上。去节点页点「公开免费节点」，我帮你实测几条能用的';
  }

  /// 连接中把 select 组切到目标节点。成功后重置采样，等下一轮延迟/出口回填。
  Future<bool> _fastSwitchTo(NodeEntry target) async {
    final ok = await _probe.selectProxy(probeName(target));
    if (!ok) return false;
    data.currentNodeId = target.id;
    target.lastUsedAt = DateTime.now();
    delayMs = target.delayMs;
    exit = ExitInfo.unknown;
    _probe.reset();
    _scheduleSave();
    _notify();
    Timer(const Duration(seconds: 2), () => unawaited(_liveDelay.sampleOnce()));
    unawaited(_sampleExit());
    return true;
  }

  /// 换节点兜底：这次还没试过的节点里，优先实测过的、快的，其次随便挑一条。
  NodeEntry? _fallbackNode() {
    if (_autoTried.length >= 3) return null;
    final candidates = data.nodes
        .where(
          (n) => n.id != data.currentNodeId && !_autoTried.contains(n.id),
        )
        .toList()
      ..sort((a, b) => (a.delayMs ?? 99999).compareTo(b.delayMs ?? 99999));
    return candidates.isEmpty ? null : candidates.first;
  }

  void _leaveRunning({required bool clean}) {
    _wasRunning = false;
    _sessionClean = clean;
    _traffic?.cancel();
    _traffic = null;
    _liveDelay.stop();
    _closeSession();
    _notify();
  }

  void _listenTraffic() {
    _traffic?.cancel();
    _traffic = _probe.traffic().listen((bytes) {
      sessionBytes += bytes;
      data.addBytes(bytes);
      _scheduleSave(delay: const Duration(seconds: 8));
      _notify();
    });
  }

  /// 连接中量到的延迟写回这条节点：节点行才会从「待测」变成真实数字。
  /// 走的是正在跑的引擎自己的控制口，随时可测，不影响连接。
  void _applyLiveDelay(int ms) {
    if (_disposed) return;
    final node = currentNode;
    var touched = false;
    if (node != null) {
      touched = node.delayMs != ms || node.lastResult != 'ok' || node.pendingProbe;
      node
        ..delayMs = ms
        ..lastTestAt = DateTime.now()
        ..lastResult = 'ok'
        ..pendingProbe = false;
      if (touched) _scheduleSave();
    }
    if (ms != delayMs) {
      delayMs = ms;
      _notify();
    } else if (touched) {
      _notify();
    }
  }

  /// 连接中立刻补测一次「正在用的这条」并写回节点（也供测试驱动）。
  Future<void> sampleLiveDelayNow() => _liveDelay.sampleOnce();

  /// 出口信息要试到底：免费节点经常有的接口不通，连着却不显示出口，
  /// 用户就没法判断自己现在「像哪个国家的人」。
  Future<void> _sampleExit() async {
    for (var attempt = 0; attempt < 3; attempt++) {
      if (!connected || _disposed) return;
      final info = await _probe.exitInfo();
      if (_disposed || !connected) return;
      if (info.ip.isNotEmpty) {
        exit = info;
        _notify();
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 3));
    }
    if (_disposed) return;
    exit = ExitInfo.unknown;
    _notify();
  }

  Future<void> connect() async {
    if (busy || connected) return;
    // 自动实测还在跑就让它立刻收手：临时引擎和隧道共用同一套端口/内核，
    // 实测收尾时的 probeStop 会把刚起来的隧道顺手停掉（手机上尤其明显）。
    if (_scheduler.running) {
      notice = '正在实测节点，先停下来连接';
      _notify();
      _probeAbort = true; // 正在量的那一批在下一小批后面就停
      _scheduler.abort(); // 排队的轮次也别再起
      await _scheduler.idle;
      _scheduler.resume();
      if (busy || connected || _disposed) return;
    }
    // 用户自己点的连接，重置自动换节点的次数（自动兜底时不清，避免无限换）。
    if (!_recovering) _autoTried.clear();
    final node = currentNode ?? (data.nodes.isNotEmpty ? data.nodes.first : null);
    if (node == null) {
      notice = '先在「节点」里加一条链接，再加也能一键连';
      _notify();
      return;
    }
    if (data.currentNodeId != node.id) {
      data.currentNodeId = node.id;
    }
    if (!_bridge.platformSupported) {
      notice = '这台电脑还不能连接，先装到手机上用';
      _notify();
      return;
    }
    connecting = true;
    delayMs = null;
    exit = ExitInfo.unknown;
    sessionBytes = 0;
    _notify();

    final allowed = await _bridge.prepare();
    if (!allowed) {
      connecting = false;
      notice = '还没允许使用 VPN。再点一次连接，在系统弹窗里点「确定」';
      _notify();
      return;
    }

    _sessionStart = DateTime.now();
    // 把候选链接一起交给引擎（选中的排第一 = select 组默认选中）。
    // 引擎内切换节点秒级生效不断网（评估 10 C-5）；这里传链接只是备好候选池。
    final others = data.nodes
        .where((n) => n.id != node.id)
        .toList()
      ..sort((a, b) => (a.delayMs ?? 99999).compareTo(b.delayMs ?? 99999));
    final links = [
      node.raw,
      ...others.take(59).map((n) => n.raw),
    ].join('\n');
    final started = await _bridge.start(links, split: smartSplit);
    if (!started) {
      connecting = false;
      notice = '连接没有起来，再点一次试试';
      _notify();
      return;
    }

    for (var i = 0; i < 24; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final s = await _bridge.status();
      status = s;
      if (s.isRunning) {
        _enterRunning();
        return;
      }
      if (s.state == 'error' || s.engineState == 'error') {
        connecting = false;
        notice = friendlyEngineError(s.engineError ?? s.error);
        _notify();
        return;
      }
      _notify();
    }
    connecting = false;
    notice = '等太久还没连上，换个节点试试';
    _notify();
  }

  Future<void> disconnect() async {
    if (!connected && !busy) return;
    await _bridge.stop();
    _leaveRunning(clean: true);
    status = await _bridge.status();
    _notify();
    // 连接一断，之前攒下的自动实测立刻补上（用户点了断开也一样）。
    unawaited(resumeDeferredProbe());
  }

  /// 关窗口时调用：先断开、把系统代理还原，再让程序退出。
  /// 不然代理指着一个已经没了的端口，用户会以为网坏了。
  Future<void> shutdown() async {
    _ticker?.cancel();
    try {
      if (connected || busy) {
        await disconnect().timeout(const Duration(seconds: 5));
      }
    } catch (_) {
      // 超时也要放行，退出前引擎已经尽力还原
    }
  }

  Future<void> toggle() async {
    if (connected) {
      await disconnect();
    } else {
      await connect();
    }
  }

  void _closeSession() {
    final start = _sessionStart;
    if (start == null) return;
    final node = currentNode;
    if (sessionBytes > 0 || DateTime.now().difference(start).inSeconds > 5) {
      data.sessions.insert(
        0,
        SessionRecord(
          nodeName: node?.name ?? '未知节点',
          regionKey: node?.regionKey ?? 'other',
          startedAt: start,
          endedAt: DateTime.now(),
          bytes: sessionBytes,
          clean: _sessionClean,
        ),
      );
    }
    _sessionStart = null;
    _scheduleSave(immediate: true);
  }

  /// 粘贴一条或多条分享链接。返回成功加入的条数。
  int addNodes(String text) {
    final lines = text
        .split(RegExp(r'[\r\n]+'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && e.contains('://'));
    var added = 0;
    for (final line in lines) {
      final duplicate = data.nodes.any((n) => n.raw == line);
      if (duplicate) continue;
      final id = 'n${DateTime.now().microsecondsSinceEpoch}_$added';
      final node = NodeEntry.parse(line, id: id);
      if (node == null) continue;
      data.nodes.add(node);
      added++;
    }
    if (added > 0) {
      data.currentNodeId ??= data.nodes.first.id;
      _scheduleSave(immediate: true);
      _notify();
    }
    return added;
  }

  /// 资源中心/订阅拿回来的一批节点。按 协议|host|port 去重——同一台机器
  /// 上 vless:443 和 trojan:443 是两条不同的线，不能合并（评估 05 §1 ⑦）。
  ///
  /// 返回每个入参在列表里对应的节点 id，顺序与入参一致：新加的给新 id，
  /// 已经存在的复用原 id，并把这次的实测结果写进去。
  /// 调用方靠这个 id 才能选中刚测好的那条（入参自带的是临时 id，选中会变“未选”）。
  List<String> addNodeEntries(Iterable<NodeEntry> incoming, {String sourceId = 'manual'}) {
    final ids = <String>[];
    var added = 0;
    var touched = false;
    final keys = {for (final n in data.nodes) nodeDedupKey(n): n};
    for (final node in incoming) {
      final existing = keys[nodeDedupKey(node)];
      if (existing != null) {
        // 同一条线：参数变了就更新链接，实测结果照写，收藏与名字不动。
        if (existing.raw != node.raw) {
          existing.raw = node.raw;
          touched = true;
        }
        if (existing.missing) {
          // 这条线还在最新清单里，把上一轮打的「消失」标记收回。
          existing.missing = false;
          touched = true;
        }
        if (node.delayMs != null && existing.delayMs != node.delayMs) {
          existing
            ..delayMs = node.delayMs
            ..lastTestAt = DateTime.now()
            ..lastResult = 'ok';
          touched = true;
        }
        if (existing.sourceId != sourceId && sourceId != 'manual') {
          existing.sourceId = sourceId;
          touched = true;
        }
        ids.add(existing.id);
        continue;
      }
      final fresh = NodeEntry(
        id: 'n${DateTime.now().microsecondsSinceEpoch}_$added',
        name: node.name,
        raw: node.raw,
        host: node.host,
        port: node.port,
        protocol: node.protocol,
        regionKey: node.regionKey,
        sourceId: sourceId,
      )
        ..delayMs = node.delayMs
        ..lastTestAt = node.delayMs != null ? DateTime.now() : null
        ..lastResult = node.delayMs != null ? 'ok' : null;
      data.nodes.add(fresh);
      keys[nodeDedupKey(fresh)] = fresh;
      ids.add(fresh.id);
      added++;
    }
    if (added > 0 || touched) {
      data.currentNodeId ??= data.nodes.first.id;
      _scheduleSave(immediate: true);
      _notify();
    }
    return ids;
  }

  void removeNode(String id) {
    data.nodes.removeWhere((n) => n.id == id);
    if (data.currentNodeId == id) {
      data.currentNodeId = data.nodes.isEmpty ? null : data.nodes.first.id;
    }
    _scheduleSave(immediate: true);
    _notify();
  }

  /// 选节点。连接中会先尝试引擎内秒切（select 组）；返回值含义：
  /// true = 不需要重连（未连接，或已秒切成功）；false = 连接中但秒切失败，
  /// 调用方应退回「断开重连」的老路。
  Future<bool> selectNode(String id) async {
    final target = data.nodes.where((n) => n.id == id).firstOrNull;
    if (target == null) return true;
    final untested = connected && target.delayMs == null;
    data.currentNodeId = id;
    _scheduleSave(immediate: true);
    // 连接中点节点 = 引擎内秒切（select 组），不再断开重建隧道。
    if (connected) {
      final switched = await _fastSwitchTo(target);
      if (!switched) {
        notice = '切换没有生效，断开重连一次就好';
        _notify();
        return false;
      }
    }
    if (untested) {
      // 用户挑了一条没实测过的，先说清楚可能会换回来，别让他以为界面卡住了。
      notice = '这条还没实测过，连上后我盯着，不通就自动换回来';
    }
    _notify();
    return true;
  }

  void toggleFavorite(String id) {
    for (final n in data.nodes) {
      if (n.id == id) n.favorite = !n.favorite;
    }
    _scheduleSave(immediate: true);
    _notify();
  }

  void clearSessions() {
    data.sessions.clear();
    _scheduleSave(immediate: true);
    _notify();
  }

  // ---- 订阅（评估 06 / 10 阶段 B） ----------------------------------------

  /// 订阅拉取函数。生产用 [fetchSubscriptionBody]；测试注入替身。
  Future<(String?, String?)> Function(String url) fetchSub = fetchSubscriptionBody;

  /// 添加订阅并立即拉取一次。返回给界面看的一句话（成功或失败原因）。
  Future<String> addSubscription(String url, {String? name}) async {
    final problem = validateSubscriptionUrl(url);
    if (problem != null) return problem;
    final sub = SubRecord(
      id: 's${DateTime.now().microsecondsSinceEpoch}',
      name: (name == null || name.trim().isEmpty) ? _hostOf(url) : name.trim(),
      url: url.trim(),
      autoRefreshMinutes: 360, // 前台过期自动刷；0 可改成纯手动（UI 里可改）
    );
    data.subscriptions.add(sub);
    _scheduleSave(immediate: true);
    _notify();
    final message = await _fetchInto(sub);
    return message;
  }

  Future<String> refreshSubscription(String id) async {
    final sub = data.subscriptions.where((s) => s.id == id).firstOrNull;
    if (sub == null) return '找不到这条订阅';
    return _fetchInto(sub);
  }

  /// 前台过期自动刷新：只补状态不打扰；绝不在后台跑（ADR-004 口径）。
  Future<void> refreshStaleSubscriptions() async {
    for (final sub in data.subscriptions) {
      if (!sub.enabled || sub.autoRefreshMinutes <= 0) continue;
      final t = sub.lastFetchedAt;
      if (t != null &&
          DateTime.now().difference(t) < Duration(minutes: sub.autoRefreshMinutes)) {
        continue;
      }
      unawaited(_fetchInto(sub));
    }
  }

  void removeSubscription(String id) {
    data.subscriptions.removeWhere((s) => s.id == id);
    // 来源没了：节点保留但标记失源（列表里显示失效，可隐藏/删除，不静默清空）。
    for (final n in data.nodes) {
      if (n.sourceId == id) n.missing = true;
    }
    _scheduleSave(immediate: true);
    _notify();
  }

  void setSubscriptionAutoRefresh(String id, int minutes) {
    for (final s in data.subscriptions) {
      if (s.id == id) s.autoRefreshMinutes = minutes;
    }
    _scheduleSave(immediate: true);
    _notify();
  }

  Future<String> _fetchInto(SubRecord sub) async {
    final (body, error) = await fetchSub(sub.url);
    if (body == null) {
      // 失败保护：上次成功的结果原样保留，只记状态（评估 06 §4）。
      sub
        ..lastOk = false
        ..lastMessage = error ?? '拉取失败'
        ..lastFetchedAt = DateTime.now();
      _scheduleSave(immediate: true);
      _notify();
      return sub.lastMessage;
    }
    final hash = _contentHash(body);
    if (sub.lastOk && sub.lastContentHash == hash) {
      sub
        ..lastOk = true
        ..lastMessage = '内容没变，共 ${_countBySource(sub.id)} 条'
        ..lastFetchedAt = DateTime.now();
      _scheduleSave(immediate: true);
      _notify();
      return sub.lastMessage;
    }

    final parsed = parseImportContent(body);
    if (!parsed.ok) {
      sub
        ..lastOk = false
        ..lastMessage = parsed.error ?? '解析失败'
        ..lastFetchedAt = DateTime.now();
      _scheduleSave(immediate: true);
      _notify();
      return sub.lastMessage;
    }

    // 先把这条订阅的旧节点标记 missing，入列时仍在清单里的会被清回 false，
    // 这样清单里消失的节点自然带上 missing（只标记，不删除）。
    for (final n in data.nodes) {
      if (n.sourceId == sub.id) n.missing = true;
    }
    final ids = addNodeEntries(parsed.nodes, sourceId: sub.id);
    // 拉回来的这批里，没有结果或结果过期的自动测一遍。连接中会先记着，
    // 断开后再补——绝不为了实测停掉正在用的连接。
    unawaited(autoProbeAfterImport(ids));
    sub
      ..lastOk = true
      ..lastMessage =
          '导入 ${parsed.nodes.length} 条${parsed.skipped > 0 ? '，跳过 ${parsed.skipped} 条' : ''}'
      ..lastFetchedAt = DateTime.now()
      ..lastContentHash = hash;
    _scheduleSave(immediate: true);
    _notify();
    return sub.lastMessage;
  }

  int _countBySource(String sourceId) =>
      data.nodes.where((n) => n.sourceId == sourceId).length;

  String _hostOf(String url) => Uri.tryParse(url)?.host ?? '订阅';

  /// 内容指纹（FNV-1a 32 位）：一样就跳过解析，不引第三方哈希包。
  String _contentHash(String s) {
    var h = 0x811c9dc5;
    for (final c in utf8.encode(s)) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h.toRadixString(16);
  }

  void clearEverything() {
    data = NwData.empty();
    sessionBytes = 0;
    delayMs = null;
    exit = ExitInfo.unknown;
    probeStatus = null;
    _scheduler.clear();
    _scheduleSave(immediate: true);
    _notify();
  }

  void clearNotice() => notice = null;

  void _scheduleSave({Duration delay = const Duration(seconds: 2), bool immediate = false}) {
    _saveTimer?.cancel();
    if (immediate) {
      _saveNow();
      return;
    }
    _saveTimer = Timer(delay, _saveNow);
  }

  Future<void> _saveNow() async {
    if (_disposed) return;
    await _store.write(data.encode());
  }

  void _notify() {
    if (_disposed) return;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.cancel();
    _saveTimer?.cancel();
    _liveDelay.stop();
    _scheduler.clear();
    _traffic?.cancel();
    super.dispose();
  }
}

/// 引擎报错翻译成人话，界面不出现任何技术字段。
String friendlyEngineError(String? raw) {
  final text = (raw ?? '').toLowerCase();
  if (text.contains('timeout') || text.contains('i/o')) {
    return '节点没有响应，可能已经失效，换一个试试';
  }
  if (text.contains('permission')) {
    return '系统拒绝了 VPN 权限，连接没有建立';
  }
  if (text.contains('refused') || text.contains('reset')) {
    return '节点拒绝了连接，换一个试试';
  }
  if (text.contains('dns') || text.contains('resolve')) {
    return '域名解析不出来，可能是网络断了';
  }
  if (text.contains('parse') || text.contains('invalid') || text.contains('yaml')) {
    return '这条节点的信息读不通，可能不完整，换一个节点试试';
  }
  return '连接被引擎停掉了，换一个节点再试';
}
