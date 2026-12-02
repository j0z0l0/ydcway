// 电脑版端到端：点「连接」→ 引擎起来 → 系统代理指过去 → 能真出去；
// 再点「断开连接」→ 引擎退掉 → 原来的代理设置还原。
//
// 需要真实网络和一条可用节点（本地 store 里已经有节点时才会跑），
// 所以不在 `flutter test` 的回归集里，用 `-d windows` 单独跑。
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ydcway/main.dart' as app;

/// Cloudflare 的 trace 接口：不限次、纯文本，能直接拿到出口 IP。
const _trace = 'https://www.cloudflare.com/cdn-cgi/trace';

String _reg(String name) {
  final r = Process.runSync('reg', [
    'query',
    r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings',
    '/v',
    name,
  ]);
  if (r.exitCode != 0) return '';
  final line = (r.stdout as String)
      .split('\n')
      .where((l) => l.contains(name))
      .first;
  return line.trim().split(RegExp(r'\s{2,}')).last.trim();
}

/// 请求一次出口，返回 IP；失败返回空串。proxy 为 null 时直连。
Future<String> _fetch({String? proxy}) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  if (proxy != null) {
    client.findProxy = (uri) => 'PROXY $proxy';
  }
  try {
    final req = await client.getUrl(Uri.parse(_trace));
    final res = await req.close().timeout(const Duration(seconds: 12));
    final body = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      debugPrint('fetch proxy=$proxy status=${res.statusCode}');
      return '';
    }
    final ip = body
        .split('\n')
        .firstWhere((l) => l.startsWith('ip='), orElse: () => '')
        .replaceFirst('ip=', '')
        .trim();
    debugPrint('fetch proxy=$proxy -> ip=$ip');
    return ip;
  } catch (e) {
    debugPrint('fetch proxy=$proxy error=$e');
    return '';
  } finally {
    client.close(force: true);
  }
}

Future<void> _settle(WidgetTester tester, {int seconds = 1}) async {
  for (var i = 0; i < seconds * 4; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    await tester.pump();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  testWidgets('连接、走代理、断开还原', (tester) async {
    await tester.pumpWidget(const app.YdcwayApp());
    await _settle(tester, seconds: 3);

    expect(find.text('连接'), findsOneWidget, reason: '首页应该有「连接」按钮');
    final directIp = await _fetch();

    await tester.tap(find.text('连接'));
    await _settle(tester, seconds: 20);

    debugPrint('ProxyEnable=${_reg('ProxyEnable')} ProxyServer=${_reg('ProxyServer')}');
    expect(find.text('断开连接'), findsOneWidget, reason: '点了连接，按钮应该变成「断开连接」');
    expect(_reg('ProxyEnable'), '0x1', reason: '系统代理应该被打开');
    expect(_reg('ProxyServer'), '127.0.0.1:17890', reason: '系统代理应该指向本机端口');

    // 免费节点时常是死的，程序会自动换；给它最多一分钟换到能用的。
    var proxyIp = '';
    for (var i = 0; i < 10 && proxyIp.isEmpty; i++) {
      proxyIp = await _fetch(proxy: '127.0.0.1:17890');
      if (proxyIp.isEmpty) await _settle(tester, seconds: 5);
    }
    debugPrint('direct=$directIp proxy=$proxyIp');
    expect(proxyIp, isNotEmpty, reason: '经本机代理口应该能出去');
    expect(proxyIp, isNot(directIp), reason: '出口应该换成节点那边的地址');

    await tester.tap(find.text('断开连接'));
    await _settle(tester, seconds: 6);

    debugPrint('restored ProxyEnable=${_reg('ProxyEnable')} ProxyServer=${_reg('ProxyServer')}');
    expect(find.text('连接'), findsOneWidget, reason: '断开后按钮应该变回「连接」');
    expect(_reg('ProxyEnable'), '0x0', reason: '断开后系统代理应该关掉');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
