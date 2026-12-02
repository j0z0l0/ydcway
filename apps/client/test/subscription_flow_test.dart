import 'package:flutter_test/flutter_test.dart';

import 'package:ydcway/engine/engine_probe.dart';
import 'package:ydcway/engine/vpn_bridge.dart';
import 'package:ydcway/state/app_state.dart';

/// 测试不碰真实存储、也不起真实引擎（自动实测的执行端给个空结果替身）。
class _MemoryStore extends NwStoreBridge {
  String? _text;

  @override
  Future<String?> read() async => _text;

  @override
  Future<void> write(String text) async => _text = text;
}

AppState _state() => AppState(
  store: _MemoryStore(),
  probeRunner: (_) async => const <NodeVerify?>[],
);

/// 订阅流程的状态测试：拉取替身注入，不碰网络、不碰平台通道。
void main() {
  Future<(String?, String?)> ok(String body) async => (body, null);
  Future<(String?, String?)> fail(String reason) async => (null, reason);

  const subBody1 = 'mixed-port: 7890\nproxies:\n'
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

  const subBody2 = 'mixed-port: 7890\nproxies:\n'
      '  - name: "a"\n'
      '    type: ss\n'
      '    server: 1.1.1.1\n'
      '    port: 8388\n'
      '    cipher: aes-128-gcm\n'
      '    password: pw\n';

  test('http 订阅被拒，不产生档案', () async {
    final state = _state();
    final msg = await state.addSubscription('http://example.com/sub');
    expect(msg, contains('https'));
    expect(state.data.subscriptions, isEmpty);
  });

  test('添加订阅：节点入库并带来源标记', () async {
    final state = _state()..fetchSub = (_) => ok(subBody1);
    final msg = await state.addSubscription('https://example.com/sub', name: '测试机场');
    expect(msg, contains('导入 2 条'));
    expect(state.data.nodes, hasLength(2));
    expect(state.data.nodes.every((n) => n.sourceId == state.data.subscriptions.first.id), isTrue);
    expect(state.data.nodes.every((n) => !n.missing), isTrue);
    expect(state.data.subscriptions.first.name, '测试机场');
  });

  test('刷新后清单里消失的节点被标记 missing（不删除）', () async {
    var body = subBody1;
    final state = _state()..fetchSub = (_) => ok(body);
    await state.addSubscription('https://example.com/sub');
    expect(state.data.nodes.where((n) => n.missing), isEmpty);

    body = subBody2; // b 从清单里消失
    final msg = await state.refreshSubscription(state.data.subscriptions.first.id);
    expect(msg, contains('导入 1 条'));
    final a = state.data.nodes.firstWhere((n) => n.host == '1.1.1.1');
    final b = state.data.nodes.firstWhere((n) => n.host == '2.2.2.2');
    expect(a.missing, isFalse);
    expect(b.missing, isTrue);
    // 消失的节点仍然在（只标记不删除）
    expect(state.data.nodes, hasLength(2));
  });

  test('内容没变时跳过解析', () async {
    final state = _state()..fetchSub = (_) => ok(subBody1);
    await state.addSubscription('https://example.com/sub');
    final msg = await state.refreshSubscription(state.data.subscriptions.first.id);
    expect(msg, contains('内容没变'));
    expect(state.data.nodes, hasLength(2));
  });

  test('拉取失败保留上次成功结果', () async {
    var body = subBody1;
    final state = _state()..fetchSub = (_) => ok(body);
    await state.addSubscription('https://example.com/sub');
    final before = state.data.nodes.length;

    state.fetchSub = (_) => fail('连不上这个地址');
    final msg = await state.refreshSubscription(state.data.subscriptions.first.id);
    expect(msg, '连不上这个地址');
    expect(state.data.nodes, hasLength(before));
    expect(state.data.subscriptions.first.lastOk, isFalse);
    expect(state.data.subscriptions.first.lastMessage, '连不上这个地址');
  });

  test('解析失败同样不清空节点', () async {
    final state = _state()..fetchSub = (_) => ok(subBody1);
    await state.addSubscription('https://example.com/sub');
    final hashBefore = state.data.subscriptions.first.lastContentHash;
    state.fetchSub = (_) => ok('<html>not a sub</html>');
    final msg = await state.refreshSubscription(state.data.subscriptions.first.id);
    expect(msg, contains('里面没有找到节点链接'));
    expect(state.data.nodes, hasLength(2));
    // 内容指纹保持在上一次成功值，恢复后才能正常走「内容没变」短路
    expect(state.data.subscriptions.first.lastContentHash, hashBefore);
  });
}
