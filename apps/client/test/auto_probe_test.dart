import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:ydcway/data/models.dart';
import 'package:ydcway/engine/engine_probe.dart';
import 'package:ydcway/engine/vpn_bridge.dart';
import 'package:ydcway/state/app_state.dart';
import 'package:ydcway/state/auto_probe_scheduler.dart';
import 'package:ydcway/state/live_delay_sampler.dart';

/// 自动实测编排 + 连接中实时延迟的单元测试。
/// 全部注入替身：不碰网络、不碰平台通道、不起引擎。

NodeEntry _node(
  String id, {
  DateTime? lastTestAt,
  String? lastResult,
  int? delayMs,
  bool missing = false,
}) => NodeEntry(
  id: id,
  name: '节点 $id',
  raw: 'vless://u@1.1.1.1:443#$id',
  host: '1.1.1.1',
  port: 443,
  protocol: 'VLESS',
  regionKey: 'jp',
  lastTestAt: lastTestAt,
  lastResult: lastResult,
  delayMs: delayMs,
  missing: missing,
);

/// 只存在内存里的存储替身：测试绝不去写真实的节点文件。
class _MemoryStore extends NwStoreBridge {
  String? _text;
  int writes = 0;

  @override
  Future<String?> read() async => _text;

  @override
  Future<void> write(String text) async {
    _text = text;
    writes++;
  }
}

class _FakeProbe extends EngineProbe {
  _FakeProbe(this.value);

  final int? value;
  int calls = 0;

  @override
  Future<int?> delay() async {
    calls++;
    return value;
  }
}

const _subBody = 'mixed-port: 7890\nproxies:\n'
    '  - name: "a"\n'
    '    type: ss\n'
    '    server: 1.1.1.1\n'
    '    port: 8388\n'
    '    cipher: aes-128-gcm\n'
    '    password: pw\n'
    '  - name: "b"\n'
    '    type: ss\n'
    '    server: 2.2.2.2\n'
    '    port: 8388\n'
    '    cipher: aes-128-gcm\n'
    '    password: pw\n';

VpnStatus _running() => const VpnStatus(
  state: 'running',
  fd: null,
  error: null,
  connectedSeconds: 3,
  engineState: 'running',
  engineError: null,
  engineVersion: null,
  establishCount: 1,
);

void main() {
  group('AutoProbeScheduler', () {
    test('拉取后触发：没结果的自动测，成功写延迟、失败归失效', () async {
      var calls = 0;
      final scheduler = AutoProbeScheduler(
        runner: (nodes) async {
          calls++;
          return [const NodeVerify(120, null), const NodeVerify(null, '超时')];
        },
        isConnected: () => false,
      );
      final a = _node('a');
      final b = _node('b');

      final outcome = await scheduler.schedule([a, b]);

      expect(calls, 1);
      expect(outcome.ran, isTrue);
      expect(outcome.measured, 2);
      expect(outcome.ok, 1);
      expect(outcome.dead, 1);
      expect(a.lastResult, 'ok');
      expect(a.delayMs, 120);
      expect(a.effectiveDelayMs, 120);
      expect(a.pendingProbe, isFalse);
      expect(b.lastResult, 'dead');
      expect(b.delayMs, isNull);
      expect(b.effectiveDelayMs, isNull);
    });

    test('30 分钟内有结果的不重测，过期的才测', () async {
      final now = DateTime(2026, 11, 19, 12);
      var calls = 0;
      List<NodeEntry> measured = const [];
      final scheduler = AutoProbeScheduler(
        runner: (nodes) async {
          calls++;
          measured = nodes;
          return [const NodeVerify(200, null)];
        },
        isConnected: () => false,
        clock: () => now,
      );
      final fresh = _node(
        'fresh',
        lastTestAt: now.subtract(const Duration(minutes: 5)),
        lastResult: 'ok',
        delayMs: 300,
      );
      final stale = _node(
        'stale',
        lastTestAt: now.subtract(const Duration(minutes: 40)),
        lastResult: 'ok',
        delayMs: 900,
      );

      final outcome = await scheduler.schedule([fresh, stale]);

      expect(calls, 1);
      expect(outcome.skipped, 1);
      expect(measured.map((n) => n.id), ['stale']);
      expect(fresh.delayMs, 300); // 没被动过
      expect(stale.delayMs, 200); // 重测后更新
    });

    test('连接中推迟：一条都不测，标待测；断开后自动补测', () async {
      var connected = true;
      var calls = 0;
      final scheduler = AutoProbeScheduler(
        runner: (nodes) async {
          calls++;
          return [for (final _ in nodes) const NodeVerify(88, null)];
        },
        isConnected: () => connected,
      );
      final a = _node('a');

      final deferred = await scheduler.schedule([a]);
      expect(calls, 0); // 绝不为实测掐掉正在用的连接
      expect(deferred.deferred, isTrue);
      expect(deferred.waiting, 1);
      expect(a.pendingProbe, isTrue);
      expect(a.lastResult, isNull);
      expect(scheduler.hasDeferred, isTrue);

      // 还连着的时候补测也不动
      expect(await scheduler.onDisconnected(), isNull);
      expect(calls, 0);

      connected = false;
      final resumed = await scheduler.onDisconnected();
      expect(calls, 1);
      expect(resumed, isNotNull);
      expect(resumed!.measured, 1);
      expect(a.lastResult, 'ok');
      expect(a.delayMs, 88);
      expect(a.pendingProbe, isFalse);
      expect(scheduler.hasDeferred, isFalse);
    });

    test('单轮有上限：超出的留作待测', () async {
      final scheduler = AutoProbeScheduler(
        runner: (nodes) async => [for (final _ in nodes) const NodeVerify(70, null)],
        isConnected: () => false,
        maxNodes: 2,
      );
      final nodes = [for (var i = 0; i < 5; i++) _node('n$i')];

      final outcome = await scheduler.schedule(nodes);

      expect(outcome.measured, 2);
      expect(outcome.waiting, 3);
      expect(nodes.where((n) => n.lastResult == 'ok'), hasLength(2));
      expect(nodes.where((n) => n.pendingProbe), hasLength(3));
    });

    test('引擎没起来（整批空）：一条都不判死，留待测', () async {
      final scheduler = AutoProbeScheduler(
        runner: (_) async => const <NodeVerify?>[],
        isConnected: () => false,
      );
      final a = _node('a');

      final outcome = await scheduler.schedule([a]);

      expect(outcome.measured, 0);
      expect(outcome.waiting, 1);
      expect(a.lastResult, isNull);
      expect(a.pendingProbe, isTrue);
      expect(scheduler.hasDeferred, isTrue);
    });

    test('来源清单里已经消失的节点不占实测名额', () async {
      var calls = 0;
      final scheduler = AutoProbeScheduler(
        runner: (_) async {
          calls++;
          return const <NodeVerify?>[];
        },
        isConnected: () => false,
      );

      final outcome = await scheduler.schedule([_node('gone', missing: true)]);

      expect(calls, 0);
      expect(outcome.skipped, 1);
    });

    test('整批一条都没通：不判死，留待测（多半是这会儿没网）', () async {
      final scheduler = AutoProbeScheduler(
        runner: (nodes) async =>
            [for (final _ in nodes) const NodeVerify(null, '超时')],
        isConnected: () => false,
      );
      final nodes = [for (var i = 0; i < 4; i++) _node('n$i')];

      final outcome = await scheduler.schedule(nodes);

      expect(outcome.measured, 0);
      expect(outcome.dead, 0);
      expect(outcome.waiting, 4);
      expect(nodes.every((n) => n.lastResult == null), isTrue);
      expect(nodes.every((n) => n.pendingProbe), isTrue);
    });

    test('已经有一轮在跑：新的这批等它收尾再排，不并发起两个引擎', () async {
      var calls = 0;
      final gate = Completer<List<NodeVerify?>>();
      final scheduler = AutoProbeScheduler(
        runner: (nodes) {
          calls++;
          if (calls == 1) return gate.future;
          return Future<List<NodeVerify?>>.value(
            [for (final _ in nodes) const NodeVerify(30, null)],
          );
        },
        isConnected: () => false,
      );
      final a = _node('a');
      final b = _node('b');

      final first = scheduler.schedule([a]);
      await Future<void>.delayed(Duration.zero);
      final second = scheduler.schedule([b]);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(calls, 1); // 第二批发实测请求被挡在外面

      gate.complete([const NodeVerify(90, null)]);
      await first;
      await second;

      expect(calls, 2);
      expect(a.delayMs, 90);
      expect(b.delayMs, 30);
    });

    test('实测还在跑时 idle 不会提前完成（连接要等它收尾）', () async {
      final gate = Completer<List<NodeVerify?>>();
      final scheduler = AutoProbeScheduler(
        runner: (_) => gate.future,
        isConnected: () => false,
      );
      final a = _node('a');

      final round = scheduler.schedule([a]);
      await Future<void>.delayed(Duration.zero);
      expect(scheduler.running, isTrue);

      var idle = false;
      unawaited(scheduler.idle.then((_) => idle = true));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(idle, isFalse);

      gate.complete([const NodeVerify(50, null)]);
      await round;
      await Future<void>.delayed(Duration.zero);
      expect(idle, isTrue);
      expect(a.delayMs, 50);
    });
  });

  group('AppState 编排', () {
    test('订阅拉取成功后自动实测这批，没结果的不留「未测」', () async {
      var calls = 0;
      final state = AppState(
        store: _MemoryStore(),
        probeRunner: (nodes) async {
          calls++;
          return [for (final _ in nodes) const NodeVerify(88, null)];
        },
      )..fetchSub = (_) async => (_subBody, null);

      await state.addSubscription('https://example.com/sub');
      await pumpEventQueue();

      expect(calls, 1);
      expect(state.data.nodes, hasLength(2));
      expect(state.data.nodes.every((n) => n.lastResult == 'ok'), isTrue);
      expect(state.data.nodes.every((n) => n.effectiveDelayMs == 88), isTrue);
      expect(state.probeStatus, contains('实测了 2 条'));
      state.dispose();
    });

    test('连接中拉回来的先标待测，断开后才补测', () async {
      var calls = 0;
      final state = AppState(
        store: _MemoryStore(),
        probeRunner: (nodes) async {
          calls++;
          return [for (final _ in nodes) const NodeVerify(66, null)];
        },
      );
      state.status = _running();

      final ids = state.addNodeEntries([
        _node('x'),
        _node('y'),
      ], sourceId: 'free');
      final line = await state.autoProbeAfterImport(ids);

      expect(calls, 0);
      expect(line, contains('断开连接'));
      expect(state.data.nodes.every((n) => n.pendingProbe), isTrue);

      // 断开：连接状态回落，补测排队的那批
      state.status = VpnStatus.idle;
      await state.resumeDeferredProbe();
      await pumpEventQueue();

      expect(calls, 1);
      expect(state.data.nodes.every((n) => n.lastResult == 'ok'), isTrue);
      expect(state.data.nodes.every((n) => n.pendingProbe), isFalse);
      expect(state.probeStatus, contains('能走通'));
      state.dispose();
    });

    test('打开应用：清单里没测过的自动测一遍，用户不用手点', () async {
      var calls = 0;
      final state = AppState(
        store: _MemoryStore(),
        probeRunner: (nodes) async {
          calls++;
          return [for (final _ in nodes) const NodeVerify(55, null)];
        },
      );
      state.loaded = true;
      state.status = VpnStatus.idle;
      state.data.nodes.addAll([_node('a'), _node('b'), _node('c')]);

      await state.autoProbePending();

      expect(calls, 1);
      expect(state.data.nodes.every((n) => n.lastResult == 'ok'), isTrue);
      expect(state.data.nodes.every((n) => n.effectiveDelayMs == 55), isTrue);
      expect(state.probeStatus, contains('实测了 3 条'));

      // 结果还新鲜：再触发不会重复起引擎。
      await state.autoProbePending();
      expect(calls, 1);
      state.dispose();
    });

    test('连着的时候打开：先记着不测，断开后自动补', () async {
      var calls = 0;
      final state = AppState(
        store: _MemoryStore(),
        probeRunner: (nodes) async {
          calls++;
          return [for (final _ in nodes) const NodeVerify(77, null)];
        },
      );
      state.loaded = true;
      state.status = _running();
      state.data.nodes.add(_node('a'));

      await state.autoProbePending();

      expect(calls, 0); // 绝不为实测掐掉正在用的连接
      expect(state.data.nodes.single.pendingProbe, isTrue);
      expect(state.probeStatus, contains('断开连接'));

      state.status = VpnStatus.idle;
      await state.resumeDeferredProbe();
      await pumpEventQueue();

      expect(calls, 1);
      expect(state.data.nodes.single.lastResult, 'ok');
      state.dispose();
    });

    test('断开后顺手补测清单里没测过的（没有攒下的批次）', () async {
      var calls = 0;
      final state = AppState(
        store: _MemoryStore(),
        probeRunner: (nodes) async {
          calls++;
          return [for (final _ in nodes) const NodeVerify(91, null)];
        },
      );
      state.loaded = true;
      state.status = VpnStatus.idle;
      state.data.nodes.add(_node('a'));

      await state.resumeDeferredProbe();
      await pumpEventQueue();

      expect(calls, 1);
      expect(state.data.nodes.single.lastResult, 'ok');
      state.dispose();
    });

    test('点了连接就立刻收手：排队的轮次一条都不测', () async {
      var calls = 0;
      final scheduler = AutoProbeScheduler(
        runner: (nodes) async {
          calls++;
          return [for (final _ in nodes) const NodeVerify(40, null)];
        },
        isConnected: () => false,
      );
      final a = _node('a');

      scheduler.abort();
      final outcome = await scheduler.schedule([a]);

      expect(calls, 0);
      expect(outcome.deferred, isTrue);
      expect(scheduler.hasDeferred, isTrue);

      scheduler.resume();
      final resumed = await scheduler.onDisconnected();
      expect(calls, 1);
      expect(resumed?.measured, 1);
      expect(a.lastResult, 'ok');
    });
  });

  group('精选清单（最快 10 条 + 各国前 3）', () {
    NodeEntry mk(String id, String region, int delay, {String result = 'ok'}) =>
        NodeEntry(
          id: id,
          name: '节点$id',
          raw: 'vless://u@3.3.3.3:443#$id',
          host: '3.3.3.3',
          port: 443,
          protocol: 'VLESS',
          regionKey: region,
          lastTestAt: DateTime.now(),
          lastResult: result,
          delayMs: result == 'ok' ? delay : null,
        );

    test('保留最快 10 条与各国前 3：去重，不硬凑不存在的', () {
      final state = AppState(store: _MemoryStore());
      state.data.nodes.addAll([
        for (var i = 1; i <= 8; i++) mk('us$i', 'us', 100 + i),
        for (var i = 1; i <= 4; i++) mk('jp$i', 'jp', 200 + i),
        for (var i = 1; i <= 4; i++) mk('sg$i', 'sg', 300 + i),
      ]);

      final curated = state.curatedNodes;
      final ids = curated.map((n) => n.id).toSet();
      // 最快 10 = us1~us8 + jp1 + jp2；各国前 3 再补 jp3、sg1~sg3，去重后 14 条。
      expect(ids, hasLength(14));
      expect(ids, containsAll(['us1', 'us4', 'us8', 'jp1', 'jp3', 'sg1', 'sg3']));
      // 既不在各国前 3、也不在整体前 10 的被藏起来。
      expect(ids, isNot(contains('jp4')));
      expect(ids, isNot(contains('sg4')));
      // 按延迟升序。
      final delays = curated.map((n) => n.delayMs!).toList();
      expect(delays, orderedEquals(delays.toList()..sort()));
      state.dispose();
    });

    test('失效与未测的不进精选', () {
      final state = AppState(store: _MemoryStore());
      state.data.nodes.addAll([
        mk('d1', 'us', 50, result: 'dead'),
        mk('o1', 'jp', 80),
        NodeEntry(
          id: 'u1',
          name: '节点u1',
          raw: 'vless://u@3.3.3.3:443#u1',
          host: '3.3.3.3',
          port: 443,
          protocol: 'VLESS',
          regionKey: 'sg',
        ),
      ]);

      expect(state.curatedNodes.map((n) => n.id), equals(['o1']));
      state.dispose();
    });

    test('正在用的节点不在「最快」里也一定保留', () {
      final state = AppState(store: _MemoryStore());
      state.data.nodes.addAll([
        for (var i = 1; i <= 10; i++) mk('n$i', 'us', i),
      ]);
      state.data.currentNodeId = 'n10'; // 最慢那条正在用

      expect(state.curatedNodes.map((n) => n.id), contains('n10'));
      state.dispose();
    });

    test('没有能走的节点时精选为空，页面退回全量', () {
      final state = AppState(store: _MemoryStore());
      state.data.nodes.add(mk('d1', 'us', 50, result: 'dead'));

      expect(state.curatedNodes, isEmpty);
      state.dispose();
    });
  });

  group('连接中的实时延迟', () {
    test('连接建立后立刻测一次，随后按间隔轮询', () async {
      var calls = 0;
      final seen = <int>[];
      final sampler = LiveDelaySampler(
        sample: () async {
          calls++;
          return 42;
        },
        onDelay: seen.add,
        interval: const Duration(milliseconds: 20),
      );

      await sampler.start();
      expect(calls, 1); // 刚连上就测，节点行立刻有数字
      expect(seen, [42]);
      expect(sampler.running, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(calls, greaterThanOrEqualTo(2));

      sampler.stop();
      final after = calls;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(calls, after); // 停了就不再打控制口
    });

    test('连接中量到的延迟写回节点：行从「待测」变成数字', () async {
      final probe = _FakeProbe(66);
      final state = AppState(store: _MemoryStore(), probe: probe);
      final node = _node('a');
      state.data.nodes.add(node);
      state.data.currentNodeId = node.id;

      await state.sampleLiveDelayNow();

      expect(probe.calls, 1);
      expect(node.lastResult, 'ok');
      expect(node.lastTestAt, isNotNull);
      expect(node.delayMs, 66);
      expect(node.effectiveDelayMs, 66); // 列表里显示「66 毫秒」而不是「待测」
      expect(node.pendingProbe, isFalse);
      expect(state.delayMs, 66); // 首页的实时延迟跟着走
      state.dispose();
    });

    test('连接中测不到不影响节点原有结论', () async {
      final state = AppState(store: _MemoryStore(), probe: _FakeProbe(null));
      final node = _node('a', lastResult: 'ok', lastTestAt: DateTime.now(), delayMs: 120);
      state.data.nodes.add(node);
      state.data.currentNodeId = node.id;

      await state.sampleLiveDelayNow();

      expect(node.delayMs, 120);
      expect(node.lastResult, 'ok');
      expect(state.delayMs, isNull);
      state.dispose();
    });
  });
}
