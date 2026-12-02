import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ydcway/data/models.dart';
import 'package:ydcway/engine/vpn_status.dart';
import 'package:ydcway/state/app_state.dart';
import 'package:ydcway/theme/nw_theme.dart';
import 'package:ydcway/ui/shell.dart';
import 'fakes.dart';

/// 国内网站直连开关。此前手机版点击没有反应，只能停在默认的「开」。
/// 这组用例锁住：开关在手机上必须真的能切、能存、能在连着时重连。
void main() {
  AppState phoneState({FakeVpnBridge? bridge, FakeStoreBridge? store}) {
    final s = AppState(
      bridge: bridge,
      store: store,
      probe: FakeEngineProbe(),
      isDesktop: () => false, // 测试机是 Windows，注入成手机路径
    );
    s
      ..data = NwData()
      ..loaded = true;
    return s;
  }

  testWidgets('手机上点击「国内网站直连」能把开关切到关', (tester) async {
    final state = phoneState();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildNwTheme(),
        home: NwShell(state: state, initialTab: 3),
      ),
    );
    await tester.pumpAndSettle();

    expect(state.smartSplit, true);
    expect(find.text('开 · 只让国外走节点'), findsOneWidget);

    await tester.tap(find.text('开 · 只让国外走节点'));
    await tester.pumpAndSettle();

    expect(state.smartSplit, false);
    expect(state.data.smartSplit, false);
    expect(find.text('关 · 全部走节点'), findsOneWidget);
    expect(find.textContaining('重连一次'), findsOneWidget);
  });

  testWidgets('再点一次能切回开，来回切不卡住', (tester) async {
    final state = phoneState();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildNwTheme(),
        home: NwShell(state: state, initialTab: 3),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('开 · 只让国外走节点'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关 · 全部走节点'));
    await tester.pumpAndSettle();

    expect(state.smartSplit, true);
    expect(find.text('开 · 只让国外走节点'), findsOneWidget);
  });

  test('连着的时候切开关：走重连，并把新开关传给连接请求', () async {
    final bridge = FakeVpnBridge();
    final store = FakeStoreBridge();
    final state = phoneState(bridge: bridge, store: store);
    // connect() 没有节点会直接提示返回，先放一条文档保留段的假链接
    final node = NodeEntry.parse(
      'vless://11111111-2222-4333-8444-555555555555@node.example.com:443'
      '?security=tls&sni=node.example.com&type=ws&path=%2Fws#假节点',
      id: 'test-1',
    );
    state.data.nodes.add(node!);
    state.status = const VpnStatus(
      state: 'established',
      fd: 3,
      error: null,
      connectedSeconds: 1,
      engineState: 'running',
      engineError: null,
      engineVersion: 'test',
      establishCount: 1,
    );

    await state.setSmartSplit(false);

    expect(state.smartSplit, false);
    expect(bridge.stopped, true);
    expect(bridge.starts, isNotEmpty);
    expect(bridge.starts.last['split'], false);
    expect(store.written, isNotEmpty);
    expect(store.written.last, contains('"smartSplit":false'));
    state.dispose();
  });

  test('设置随数据一起存盘，下次打开还是关', () async {
    final store = FakeStoreBridge();
    final state = phoneState(store: store);
    await state.setSmartSplit(false);
    state.dispose();

    final restored = NwData.decode(store.written.last);
    expect(restored.smartSplit, false);
  });
}
