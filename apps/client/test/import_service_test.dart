import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:ydcway/data/import_service.dart';
import 'package:ydcway/data/models.dart';

void main() {
  group('订阅地址校验（SSRF 防线第一层）', () {
    test('http 被拒绝', () {
      expect(validateSubscriptionUrl('http://example.com/sub'), isNotNull);
    });

    test('https 通过', () {
      expect(validateSubscriptionUrl('https://example.com/sub?token=x'), isNull);
    });

    test('没有主机名 / 带账号密码被拒绝', () {
      expect(validateSubscriptionUrl('https:///path'), isNotNull);
      expect(validateSubscriptionUrl('https://user:pass@example.com/sub'), isNotNull);
    });

    test('不是网址被拒绝', () {
      expect(validateSubscriptionUrl('vless://uuid@host:443'), isNotNull);
      expect(validateSubscriptionUrl('随便一串字'), isNotNull);
    });

    test('内网段逐个拒绝', () {
      for (final ip in [
        '127.0.0.1', '10.0.0.5', '172.16.1.1', '172.31.9.9', '192.168.1.1',
        '169.254.169.254', '100.64.0.1', '0.0.0.1', '224.0.0.1', '198.18.0.1',
        '::1', 'fe80::1', 'fd00::1',
      ]) {
        expect(isForbiddenAddress(ip), isTrue, reason: ip);
      }
    });

    test('公网地址放行', () {
      for (final ip in ['8.8.8.8', '1.1.1.1', '104.16.1.1', '2606:4700::1']) {
        expect(isForbiddenAddress(ip), isFalse, reason: ip);
      }
    });
  });

  group('内容嗅探与解析', () {
    test('明文链接列表', () {
      final body = 'vless://u1@1.2.3.4:443?security=tls#JP1\ntrojan://pw@5.6.7.8:443#US1\n';
      final r = parseImportContent(body);
      expect(r.ok, isTrue);
      expect(r.format, 'links');
      expect(r.nodes, hasLength(2));
      expect(r.nodes[0].host, '1.2.3.4');
    });

    test('整段 base64', () {
      final body = base64.encode(utf8.encode('vless://u1@1.2.3.4:443#JP1\nvless://u2@5.6.7.8:443#SG1'));
      final r = parseImportContent(body);
      expect(r.ok, isTrue);
      expect(r.nodes, hasLength(2));
    });

    test('vmess 链接能解析出主机与备注', () {
      final json = jsonEncode({
        'ps': '东京 01', 'add': '9.9.9.9', 'port': '443', 'id': 'uuid-x',
      });
      final link = 'vmess://${base64.encode(utf8.encode(json))}';
      final node = NodeEntry.parse(link, id: 't1');
      expect(node, isNotNull);
      expect(node!.host, '9.9.9.9');
      expect(node.port, 443);
      expect(node.name, '东京 01');
      expect(node.protocol, 'VMESS');
    });

    test('sing-box JSON 被明确告知不支持', () {
      final r = parseImportContent('{"outbounds": [], "inbounds": []}');
      expect(r.format, 'unsupported');
      expect(r.error, contains('sing-box'));
    });

    test('无关内容给可读错误', () {
      final r = parseImportContent('<html>nothing here</html>');
      expect(r.ok, isFalse);
      expect(r.error, isNotNull);
    });
  });

  group('Clash 受限子集', () {
    const header = 'mixed-port: 7890\nmode: rule\nproxies:\n';

    test('vless+reality/ws/ss/trojan 全部转换', () {
      final yamlText = '''
$header  - name: "jp-reality"
    type: vless
    server: 1.2.3.4
    port: 443
    uuid: 11111111-2222-3333-4444-555555555555
    tls: true
    client-fingerprint: chrome
    reality-opts:
      public-key: pbk-value
      short-id: "0123abcd"
    servername: www.example.com
    flow: xtls-rprx-vision
  - name: "jp-ws"
    type: vless
    server: cdn.example.jp
    port: 8443
    uuid: 11111111-2222-3333-4444-555555555556
    tls: true
    network: ws
    ws-opts:
      path: /ws
      headers:
        Host: real.example.jp
  - name: "ss-1"
    type: ss
    server: 5.6.7.8
    port: 8388
    cipher: chacha20-ietf-poly1305
    password: "pw-1"
  - name: "trojan-1"
    type: trojan
    server: 9.9.9.9
    port: 443
    password: "pw-2"
    sni: t.example.com
''';
      final r = parseImportContent(yamlText);
      expect(r.ok, isTrue, reason: r.error);
      expect(r.format, 'clash');
      expect(r.nodes, hasLength(4));

      final reality = r.nodes[0];
      expect(reality.protocol, 'VLESS');
      expect(reality.host, '1.2.3.4');
      expect(reality.raw, contains('security=reality'));
      expect(reality.raw, contains('pbk=pbk-value'));
      expect(reality.raw, contains('sid=0123abcd'));
      expect(reality.raw, contains('sni=www.example.com'));
      expect(reality.raw, contains('flow=xtls-rprx-vision'));

      final ws = r.nodes[1];
      expect(ws.raw, contains('type=ws'));
      expect(ws.raw, contains('path=%2Fws'));
      expect(ws.raw, contains('host=real.example.jp'));

      final ss = r.nodes[2];
      expect(ss.protocol, 'SS');
      final userinfo = ss.raw.substring(5, ss.raw.indexOf('@'));
      expect(utf8.decode(base64Url.decode(base64Url.normalize(userinfo))), 'chacha20-ietf-poly1305:pw-1');

      final trojan = r.nodes[3];
      expect(trojan.protocol, 'TROJAN');
      expect(trojan.raw, contains('sni=t.example.com'));
    });

    test('vmess 节点转换', () {
      final yamlText = '''
$header  - name: "sg"
    type: vmess
    server: 3.3.3.3
    port: 443
    uuid: 11111111-2222-3333-4444-555555555557
    tls: true
    servername: sg.example.com
''';
      final r = parseImportContent(yamlText);
      expect(r.ok, isTrue, reason: r.error);
      expect(r.nodes, hasLength(1));
      expect(r.nodes[0].protocol, 'VMESS');
      // 转出的链接能被 NodeEntry.parse 圆环回来
      expect(r.nodes[0].host, '3.3.3.3');
    });

    test('proxy-providers 整份拒绝', () {
      final r = parseImportContent('proxy-providers:\n  a:\n    url: https://x\nproxies: []\n');
      expect(r.ok, isFalse);
      expect(r.error, contains('proxy-providers'));
    });

    test('script 整份拒绝', () {
      final r = parseImportContent('script:\n  code: "x"\nproxies: []\n');
      expect(r.ok, isFalse);
      expect(r.error, contains('script'));
    });

    test('未知类型按条跳过并给出数量', () {
      final yamlText = '''
$header  - name: "hy"
    type: hysteria2
    server: 1.1.1.1
    port: 443
    password: pw
  - name: "ok"
    type: ss
    server: 5.6.7.8
    port: 8388
    cipher: aes-128-gcm
    password: pw
''';
      final r = parseImportContent(yamlText);
      expect(r.ok, isTrue);
      expect(r.nodes, hasLength(1));
      expect(r.skipped, 1);
    });

    test('缺端口的条目被跳过', () {
      final yamlText = '''
$header  - name: "bad"
    type: ss
    server: 5.6.7.8
    cipher: aes-128-gcm
    password: pw
''';
      final r = parseImportContent(yamlText);
      expect(r.ok, isFalse);
      expect(r.skipped, 1);
    });
  });
}
