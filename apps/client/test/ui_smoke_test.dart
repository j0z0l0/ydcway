// 界面层的最小冒烟测试：圆环上的时间、用量格式化、节点链接解析。
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ydcway/data/models.dart';
import 'package:ydcway/theme/nw_theme.dart';
import 'package:ydcway/ui/widgets/connection_ring.dart';

void main() {
  testWidgets('未连接时圆环显示 00:00 且不显示运行时长', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildNwTheme(),
        home: const Scaffold(
          backgroundColor: NwColors.surface,
          body: Center(child: ConnectionRing(connected: false, duration: Duration.zero)),
        ),
      ),
    );
    expect(find.text('00:00'), findsOneWidget);
  });

  testWidgets('连上 12 分 34 秒时圆环显示 12:34', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildNwTheme(),
        home: const Scaffold(
          body: Center(
            child: ConnectionRing(connected: true, duration: Duration(minutes: 12, seconds: 34)),
          ),
        ),
      ),
    );
    expect(find.text('12:34'), findsOneWidget);
  });

  test('用量格式化按 KB / MB / GB 递进', () {
    expect(formatBytes(0), '0 GB');
    expect(formatBytes(900), '900 B');
    expect(formatBytes(20 * 1024), '20 KB');
    expect(formatBytes(5 * 1024 * 1024), '5.00 MB');
    expect(formatBytes(3 * 1024 * 1024 * 1024), '3.00 GB');
  });

  test('备注是原文中文时不会崩', () {
    final node = NodeEntry.parse(
      'vless://uuid@1.2.3.4:443?security=tls#日本 · 东京 01',
      id: 'n1',
    );
    expect(node, isNotNull);
    expect(node!.name, '日本 · 东京 01');
    expect(node.regionKey, 'jp');
  });

  test('备注是百分号编码时能解出中文', () {
    final node = NodeEntry.parse(
      'vless://uuid@1.2.3.4:443?security=tls#%E6%96%B0%E5%8A%A0%E5%9D%A1',
      id: 'n2',
    );
    expect(node!.name, '新加坡');
  });

  test('vless 链接能拆出主机、端口和地区', () {
    final node = NodeEntry.parse(
      'vless://11111111-2222-4333-8444-555555555555@node.example.com:43149'
          '?encryption=none&security=reality&sni=www.microsoft.com&fp=chrome'
          '&pbk=abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUV'
          '&sid=0123&type=tcp&flow=xtls-rprx-vision#%E6%97%A5%E6%9C%AC',
      id: 'n1',
    );
    expect(node!.host, 'node.example.com');
    expect(node.port, 43149);
    expect(node.protocol, 'VLESS');
    expect(node.regionKey, 'jp');
    expect(node.regionLabel, '日本');
  });
}
