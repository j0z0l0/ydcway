import 'dart:async';

import '../data/models.dart';
import '../engine/engine_probe.dart';

/// 批量实测的执行端（平台无关）。
///
/// 编排层只管「测谁、什么时候测、结果怎么写回」，怎么起引擎由注入的实现决定：
/// 手机与电脑在 AppState 里给的都是 node_verifier → VpnBridge 这条链，
/// 平台分支留在引擎桥里，不在这里分叉。
///
/// 返回列表与入参一一对应：测到的给 [NodeVerify]，这条没能测（引擎来不及
/// 处理等）给 null；整批返回空表示「引擎根本没起来」，此时一条都不该判死。
typedef ProbeRunner = Future<List<NodeVerify?>> Function(List<NodeEntry> nodes);

/// 一轮自动实测干了什么。界面上只要一句话，所以这里只留计数。
class AutoProbeOutcome {
  const AutoProbeOutcome({
    this.ran = false,
    this.deferred = false,
    this.measured = 0,
    this.ok = 0,
    this.dead = 0,
    this.waiting = 0,
    this.skipped = 0,
  });

  /// 本轮没有需要测的节点。
  static const none = AutoProbeOutcome();

  /// 真的跑了实测。
  final bool ran;

  /// 因为正在连着（或不掐网的前提下起不了临时引擎），这批先攒着。
  final bool deferred;

  /// 测出结论的条数（[ok] + [dead]）。
  final int measured;
  final int ok;
  final int dead;

  /// 仍是「待测」：超出单轮上限，或这次没测成（引擎没起来/超时）。
  final int waiting;

  /// 30 分钟内已有结果，跳过不重测。
  final int skipped;
}

/// 「拉取后自动实测」的编排：选谁、什么时候测、结果写回、连接中如何让路。
///
/// 三条硬规则（已拍板的设计）：
/// 1. 正在连着的时候绝不为实测停止连接：临时实测引擎与连接的引擎共用端口，
///    连接中先把这批记成「待测」，等断开后自动补测（[onDisconnected]）。
/// 2. 单轮有上限（[maxNodes] / [maxDuration]），超出的留作「待测」，不硬撑。
/// 3. 30 分钟内已有结果的不重复测（[freshWindow]）；手动重测不走这里，不受限。
class AutoProbeScheduler {
  AutoProbeScheduler({
    required this.runner,
    required this.isConnected,
    this.onChanged,
    DateTime Function()? clock,
    this.maxNodes = 200,
    this.maxDuration = const Duration(minutes: 3),
    this.freshWindow = const Duration(minutes: 30),
  }) : _clock = clock ?? DateTime.now;

  final ProbeRunner runner;

  /// 当前是否连着（或正在连）。连着就不能起临时引擎测。
  final bool Function() isConnected;

  /// 状态变化（写回结果、标记待测）时通知上层存盘与刷新界面。
  final void Function()? onChanged;

  /// 单轮最多测多少条，超出的留作「待测」。
  final int maxNodes;

  /// 单轮总时长上限。到点就收尾，没测到的留作「待测」。
  final Duration maxDuration;

  /// 结果新鲜期：这段时间内不自动重测。
  final Duration freshWindow;

  final DateTime Function() _clock;

  bool _running = false;
  bool _abort = false;
  final List<NodeEntry> _deferred = <NodeEntry>[];
  Completer<void>? _idle;

  bool get running => _running;

  /// 用户点了连接：正在跑的那轮尽快收手，排队的轮次也不再起。
  void abort() => _abort = true;

  /// 连接结束或回到节点页：恢复自动实测。
  void resume() => _abort = false;

  /// 这一轮实测跑完就完成。连接要等它——临时引擎和隧道共用同一套端口/内核，
  /// 实测收尾时的 probeStop 会把刚起来的隧道顺手停掉。
  Future<void> get idle {
    if (!_running) return Future<void>.value();
    return (_idle ??= Completer<void>()).future;
  }

  /// 有没有因为连接中而攒下的批次。
  bool get hasDeferred => _deferred.isNotEmpty;

  /// 这条要不要自动测：没结果、或结果已经超过 [freshWindow]。
  /// 来源清单里已经消失（missing）的不测——它连"还在不在"都不确定。
  bool needsProbe(NodeEntry node) {
    if (node.missing) return false;
    final tested = node.lastTestAt;
    if (node.lastResult == null || tested == null) return true;
    return _clock().difference(tested) >= freshWindow;
  }

  /// 一批节点入库后调用。连着就记下来等断开，否则立刻测。
  Future<AutoProbeOutcome> schedule(Iterable<NodeEntry> batch) async {
    final all = batch.toList();
    final candidates = <NodeEntry>[
      for (final node in all)
        if (needsProbe(node)) node,
    ];
    final skipped = all.length - candidates.length;
    if (candidates.isEmpty) return AutoProbeOutcome(skipped: skipped);

    // 连接中不掐网：先标「待测」，断开后再补（[onDisconnected]）。
    if (isConnected()) return _defer(candidates, skipped);

    // 用户刚点了连接：这轮先不起，记下来，连完断开再补。
    if (_abort) return _defer(candidates, skipped);

    // 已经有一轮在跑：等它收尾再排，绝不同时起两个临时引擎。
    if (_running) {
      await idle;
      if (isConnected()) return _defer(candidates, skipped);
      if (_abort) return _defer(candidates, skipped);
      // 重新筛一遍：刚才那轮可能已经把其中几条测了。
      return schedule(all);
    }

    final run = await _run(candidates);
    return AutoProbeOutcome(
      ran: run.ran,
      measured: run.measured,
      ok: run.ok,
      dead: run.dead,
      waiting: run.waiting,
      skipped: skipped,
    );
  }

  AutoProbeOutcome _defer(List<NodeEntry> candidates, int skipped) {
    _remember(candidates);
    for (final node in candidates) {
      node.pendingProbe = true;
    }
    onChanged?.call();
    return AutoProbeOutcome(
      deferred: true,
      waiting: candidates.length,
      skipped: skipped,
    );
  }

  /// 连接断开后补测之前攒下的那批。没攒东西（或还连着）时返回 null。
  Future<AutoProbeOutcome?> onDisconnected() async {
    if (_deferred.isEmpty || _running || isConnected()) return null;
    final batch = <NodeEntry>[..._deferred];
    _deferred.clear();
    return _run(batch);
  }

  /// 清掉排队（清空数据、换账号这类场景用）。
  void clear() {
    _deferred.clear();
  }

  Future<AutoProbeOutcome> _run(List<NodeEntry> candidates) async {
    // 用户点了连接：一条都不许起。
    if (_abort) return _defer(candidates, 0);
    // 执行时再筛一遍：排队这段时间里，正在用的那条可能已经被连接中的
    // 实时探测写进了新结果，没必要再起临时引擎测它。
    final fresh = <NodeEntry>[
      for (final node in candidates)
        if (needsProbe(node)) node,
    ];
    final reused = candidates.length - fresh.length;
    final head = fresh.take(maxNodes).toList();
    final overflow = fresh.skip(maxNodes).toList();
    // 全被刚才那轮或连接中的实时探测测过了：不用起引擎。
    if (head.isEmpty) return AutoProbeOutcome(skipped: reused);

    _running = true;
    for (final node in head) {
      node.pendingProbe = false;
    }
    // 超出上限的留待下一轮（下一次拉取或下一次断开），先标「待测」。
    _remember(overflow);
    for (final node in overflow) {
      node.pendingProbe = true;
    }
    onChanged?.call();

    var ok = 0;
    var dead = 0;
    var measured = 0;
    try {
      final results = await runner(head).timeout(
        maxDuration,
        onTimeout: () => const <NodeVerify?>[],
      );
      if (results.isEmpty) {
        // 引擎没起来或整批超时：一条都不判死，原样留作「待测」。
        _remember(head);
        for (final node in head) {
          node.pendingProbe = true;
        }
      } else {
        final previous = <(String?, DateTime?, int?)>[
          for (final node in head) (node.lastResult, node.lastTestAt, node.delayMs),
        ];
        for (var i = 0; i < head.length; i++) {
          final node = head[i];
          final result = i < results.length ? results[i] : null;
          if (result == null) {
            // 这条没测到：不下结论，下次再来。
            _remember(<NodeEntry>[node]);
            node.pendingProbe = true;
            continue;
          }
          node.lastTestAt = _clock();
          if (result.ok) {
            node
              ..delayMs = result.delayMs
              ..lastResult = 'ok';
            ok++;
          } else {
            // 测不通就把旧数字清掉，免得它按那个数字继续排在兜底候选里。
            node
              ..delayMs = null
              ..lastResult = 'dead';
            dead++;
          }
          measured++;
        }
        // 整批一条都没通，多半是这台设备这会儿没网/临时引擎没配好，
        // 不是这些节点全死了：不改结论，原样留作「待测」，免得一屏节点
        // 被集体收进失效里。
        if (measured >= 3 && ok == 0) {
          for (var i = 0; i < head.length; i++) {
            final node = head[i];
            if (i >= results.length || results[i] == null) continue;
            node
              ..delayMs = previous[i].$3
              ..lastTestAt = previous[i].$2
              ..lastResult = previous[i].$1
              ..pendingProbe = true;
            _remember(<NodeEntry>[node]);
          }
          measured = 0;
          dead = 0;
        }
      }
    } catch (_) {
      // 实测本身出错不能把节点判死，也不能让异常冒到拉取流程里。
      _remember(head);
      for (final node in head) {
        node.pendingProbe = true;
      }
    } finally {
      _running = false;
      _idle?.complete();
      _idle = null;
      onChanged?.call();
    }

    return AutoProbeOutcome(
      ran: true,
      measured: measured,
      ok: ok,
      dead: dead,
      waiting: overflow.length + head.length - measured,
      skipped: reused,
    );
  }

  void _remember(Iterable<NodeEntry> nodes) {
    final ids = <String>{for (final node in _deferred) node.id};
    for (final node in nodes) {
      if (ids.add(node.id)) _deferred.add(node);
    }
  }
}
