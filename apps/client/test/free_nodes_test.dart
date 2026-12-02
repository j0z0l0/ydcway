import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ydcway/data/free_nodes.dart';

void main() {
  test('明文订阅：抠出链接、去掉重复、跳过空行', () {
    const body = '''
# 注释
vless://abc@1.2.3.4:443?type=tcp#东京
vless://abc@1.2.3.4:443?type=tcp#东京
trojan://pw@5.6.7.8:8443#新加坡
vmess://eyJhZGQiOiIxMC4wLjAuMSJ9
''';
    final links = extractLinks(body);
    expect(links.length, 3);
    expect(links.first.startsWith('vless://'), isTrue);
    expect(links.last, 'vmess://eyJhZGQiOiIxMC4wLjAuMSJ9');
  });

  test('整段 base64 的订阅也能解出链接', () {
    final raw = 'vless://u@9.9.9.9:443?security=reality#大阪\nss://YWVzOnB3@10.0.0.9:8388#香港';
    final body = base64Encode(utf8.encode(raw));
    final links = extractLinks(body);
    expect(links.length, 2);
    expect(links.first, contains('9.9.9.9:443'));
  });

  test('链接尾部带标点时清掉，别把标点带进地址', () {
    final links = extractLinks('见 https://x.test 里的 vless://u@1.1.1.1:443#节点),');
    expect(links.single, 'vless://u@1.1.1.1:443#节点');
  });

  test('没有链接的正文返回空而不是抛异常', () {
    expect(extractLinks('服务器维护中'), isEmpty);
    expect(extractLinks(''), isEmpty);
  });
}
