import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:yaml/yaml.dart';

import 'free_nodes.dart' show extractLinks;
import 'models.dart';

/// 统一导入服务（评估 06）：订阅 URL / Base64 / 明文链接 / Clash YAML 受限子集。
///
/// 安全红线（SECURITY.md §3 + A-6）：
/// - 用户提供的订阅地址强制 https，逐跳校验（含重定向），拒绝内网/环回/保留地址；
/// - 响应体有大小上限，超限即断，防止把内存吃光；
/// - Clash 只解析白名单字段，遇到 providers / 脚本类配置整份拒绝；
/// - 不执行任何第三方脚本，不下载任何二进制。
const maxImportBytes = 5 << 20; // 5MB
const importTimeout = Duration(seconds: 15);

/// 解析结果：认出的节点、被跳过的数量、识别出的格式、给用户看的一句话。
class ImportParseResult {
  const ImportParseResult({
    required this.nodes,
    required this.skipped,
    required this.format,
    this.error,
  });

  final List<NodeEntry> nodes;
  final int skipped;
  final String format; // links / base64 / clash / unsupported / error
  final String? error;

  bool get ok => error == null && nodes.isNotEmpty;
}

// ───────────────────────────── URL 安全校验 ─────────────────────────────

/// 返回 null 表示通过；否则返回给用户看的原因。
String? validateSubscriptionUrl(String input) {
  final text = input.trim();
  Uri uri;
  try {
    uri = Uri.parse(text);
  } on FormatException {
    return '这不像一个网址';
  }
  if (uri.scheme != 'https') {
    return '订阅地址必须用 https';
  }
  if (uri.host.isEmpty || uri.userInfo.isNotEmpty) {
    return '订阅地址缺少主机名（也不支持带账号密码的地址）';
  }
  return null;
}

/// DNS 解析后逐 IP 校验：任何一跳落在内网/环回/保留段就拒绝（防 SSRF）。
/// 返回 null 表示通过。
Future<String?> validateSubscriptionUrlDeep(String input) async {
  final basic = validateSubscriptionUrl(input);
  if (basic != null) return basic;
  final host = Uri.parse(input.trim()).host;
  try {
    final addrs = await InternetAddress.lookup(host);
    if (addrs.isEmpty) return '域名解析不出地址';
    for (final addr in addrs) {
      if (isForbiddenAddress(addr.address)) return '订阅地址指向内网或保留地址，已拒绝';
    }
  } on SocketException {
    return '域名解析失败';
  }
  return null;
}

/// IP 是否落在禁拉取段（环回/私网/CGNAT/链路本地/组播/保留）。
/// 公开是为了让安全样本测试可以直接断言每一段（评估 11 T-S3）。
bool isForbiddenAddress(String ip) {
  final v4 = InternetAddress.tryParse(ip);
  if (v4 == null || v4.type != InternetAddressType.IPv4) {
    // IPv6：环回 / 唯一本地 / 链路本地 / v4 映射
    final lower = ip.toLowerCase();
    if (lower == '::1' || lower.startsWith('fe8') || lower.startsWith('fe9') ||
        lower.startsWith('fea') || lower.startsWith('feb') ||
        lower.startsWith('fc') || lower.startsWith('fd') ||
        lower.startsWith('::ffff:')) {
      return true;
    }
    return false;
  }
  final parts = ip.split('.').map(int.parse).toList();
  int p(int i) => parts[i];
  return p(0) == 0 || // 0.0.0.0/8
      p(0) == 10 || // RFC1918
      (p(0) == 100 && p(1) >= 64 && p(1) <= 127) || // CGNAT
      (p(0) == 127) ||
      (p(0) == 169 && p(1) == 254) || // 链路本地 + 云元数据
      (p(0) == 172 && p(1) >= 16 && p(1) <= 31) ||
      (p(0) == 192 && p(1) == 168) ||
      (p(0) == 192 && p(1) == 0 && p(2) == 2) || // TEST-NET
      (p(0) == 198 && (p(1) == 18 || p(1) == 19)) ||
      (p(0) == 198 && p(1) == 51 && p(2) == 100) ||
      (p(0) >= 224); // 组播/保留/广播
}

// ───────────────────────────── 抓取 ─────────────────────────────

/// 抓订阅正文：手动跟重定向（每一跳都过 SSRF 校验），限制大小与总时长。
/// 返回 null 表示失败，[error] 给出人话原因。
Future<(String?, String?)> fetchSubscriptionBody(String url) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..badCertificateCallback = ((cert, host, port) => false);
  try {
    var current = url.trim();
    for (var hop = 0; hop < 5; hop++) {
      final problem = await validateSubscriptionUrlDeep(current);
      if (problem != null) return (null, problem);
      final request = await client
          .openUrl('GET', Uri.parse(current))
          .timeout(importTimeout)
          .catchError((_) => throw const SocketException('连接不上'));
      request.headers.set(HttpHeaders.userAgentHeader, 'ydcway/1.0');
      final response = await request.close().timeout(importTimeout);
      if (response.isRedirect) {
        final location = response.headers.value(HttpHeaders.locationHeader);
        await response.drain<void>();
        if (location == null || location.isEmpty) return (null, '跳转地址为空');
        current = Uri.parse(current).resolve(location).toString();
        continue;
      }
      if (response.statusCode != 200) {
        return (null, '服务器返回 ${response.statusCode}');
      }
      final builder = BytesBuilder(copy: false);
      var total = 0;
      await for (final chunk in response.timeout(importTimeout)) {
        total += chunk.length;
        if (total > maxImportBytes) {
          await response.drain<void>().catchError((_) {});
          return (null, '内容超过 ${maxImportBytes >> 20}MB 上限，拒绝导入');
        }
        builder.add(chunk);
      }
      final body = utf8.decode(builder.takeBytes(), allowMalformed: true);
      if (body.trim().isEmpty) return (null, '内容是空的');
      return (body, null);
    }
    return (null, '跳转次数太多');
  } on SocketException {
    return (null, '连不上这个地址');
  } on TimeoutException {
    return (null, '等太久没等到响应');
  } catch (_) {
    return (null, '拉取失败，检查地址后重试');
  } finally {
    client.close(force: true);
  }
}

// ───────────────────────────── 内容识别与解析 ─────────────────────────────

/// 对一段内容做格式嗅探并解析出节点（评估 06 §3）。
/// 顺序：Clash YAML → 明文/整段 base64 链接 → sing-box JSON（明确说不支持）。
ImportParseResult parseImportContent(String body, {String Function()? idGen}) {
  final text = body.trim();
  if (text.isEmpty) {
    return const ImportParseResult(nodes: [], skipped: 0, format: 'error', error: '内容是空的');
  }

  // Clash：首个非注释行是常见顶层键，或正文里有 proxies: 列表。
  final looksClash = RegExp(
    r'^\s*(proxies|proxy-groups|rules|mixed-port|port)\s*:',
    multiLine: true,
  ).hasMatch(text);
  if (looksClash) {
    return _parseClash(text, idGen: idGen);
  }

  // sing-box：JSON 且有 outbounds —— 明确告知不支持，不猜。
  if (text.startsWith('{') || text.startsWith('[')) {
    final hasOutbounds = text.contains('"outbounds"');
    return ImportParseResult(
      nodes: const [],
      skipped: 0,
      format: 'unsupported',
      error: hasOutbounds ? '这是 sing-box 配置，暂不支持导入' : '认不出这段内容的格式',
    );
  }

  return _parseLinksBody(text, idGen: idGen);
}

ImportParseResult _parseLinksBody(String text, {String Function()? idGen}) {
  final links = extractLinks(text);
  final nodes = <NodeEntry>[];
  var skipped = 0;
  for (final link in links) {
    final id = idGen == null ? 'tmp_${nodes.length}' : idGen();
    final node = NodeEntry.parse(link, id: id);
    if (node == null) {
      skipped++;
      continue;
    }
    nodes.add(node);
  }
  if (nodes.isEmpty) {
    return ImportParseResult(
      nodes: const [],
      skipped: skipped,
      format: 'error',
      error: skipped > 0 ? '找到 $skipped 条链接，但都解析不出节点' : '里面没有找到节点链接',
    );
  }
  return ImportParseResult(
    nodes: nodes,
    skipped: skipped,
    format: links.length > nodes.length ? 'base64' : 'links',
  );
}

// ───────────────────────────── Clash 受限子集 ─────────────────────────────

/// Clash YAML 里允许出现的代理字段白名单；白名单之外的一律丢弃。
const _clashWhitelist = {
  'name', 'type', 'server', 'port', 'uuid', 'password', 'cipher',
  'tls', 'servername', 'sni', 'skip-cert-verify', 'network', 'udp',
  'alpn', 'client-fingerprint', 'flow', 'ws-path', 'ws-headers',
  'grpc-service-name', 'reality-opts', 'ws-opts', 'grpc-opts',
};

/// Clash 配置里整份拒绝的危险顶层键（providers / 脚本类）。
const _clashForbiddenTopKeys = {
  'proxy-providers', 'rule-providers', 'script', 'scripts', 'tunnels',
};

ImportParseResult _parseClash(String text, {String Function()? idGen}) {
  // 先做顶层危险键检查——在 yaml 解析前用文本判断，避免解析超大值。
  for (final key in _clashForbiddenTopKeys) {
    if (RegExp('^\\s*$key\\s*:', multiLine: true).hasMatch(text)) {
      return ImportParseResult(
        nodes: const [],
        skipped: 0,
        format: 'clash',
        error: '配置里有 $key（远程订阅/规则/脚本），出于安全考虑不接受',
      );
    }
  }
  dynamic doc;
  try {
    doc = loadYaml(text);
  } on YamlException catch (e) {
    return ImportParseResult(
      nodes: const [],
      skipped: 0,
      format: 'clash',
      error: 'Clash 配置解析失败：${e.message}',
    );
  } catch (_) {
    return ImportParseResult(
      nodes: const [],
      skipped: 0,
      format: 'clash',
      error: 'Clash 配置解析失败',
    );
  }
  if (doc is! Map) {
    return ImportParseResult(nodes: const [], skipped: 0, format: 'clash', error: '这不是有效的 Clash 配置');
  }
  final rawProxies = doc['proxies'];
  if (rawProxies is! List || rawProxies.isEmpty) {
    return ImportParseResult(
      nodes: const [],
      skipped: 0,
      format: 'clash',
      error: 'Clash 配置里没有 proxies 节点列表',
    );
  }

  final links = <String>[];
  var skipped = 0;
  for (final entry in rawProxies) {
    if (entry is! Map) {
      skipped++;
      continue;
    }
    // 白名单过滤：拷贝只留认识的字段，任何未知/危险字段直接不带走。
    final clean = <String, dynamic>{};
    entry.forEach((k, v) {
      final key = k.toString();
      if (_clashWhitelist.contains(key)) clean[key] = v;
    });
    final link = _clashProxyToLink(clean);
    if (link == null) {
      skipped++;
      continue;
    }
    links.add(link);
  }

  final nodes = <NodeEntry>[];
  for (final link in links) {
    final id = idGen == null ? 'tmp_${nodes.length}' : idGen();
    final node = NodeEntry.parse(link, id: id);
    if (node == null) {
      skipped++;
      continue;
    }
    nodes.add(node);
  }
  if (nodes.isEmpty) {
    return ImportParseResult(
      nodes: const [],
      skipped: skipped,
      format: 'clash',
      error: skipped > 0
          ? '有 $skipped 条代理，但支持的类型（vless/vmess/trojan/ss）之外的全部跳过了'
          : 'proxies 里没有能导入的节点',
    );
  }
  return ImportParseResult(nodes: nodes, skipped: skipped, format: 'clash');
}

/// 把白名单后的 Clash 代理映射回分享链接。返回 null 表示类型不支持或字段不全。
String? _clashProxyToLink(Map<String, dynamic> p) {
  final type = (p['type']?.toString() ?? '').toLowerCase();
  final server = p['server']?.toString() ?? '';
  var port = 0;
  final portValue = p['port'];
  if (portValue is int) port = portValue;
  if (portValue is num) port = portValue.toInt();
  if (portValue is String) port = int.tryParse(portValue) ?? 0;
  if (server.isEmpty || port <= 0) return null;

  final rawName = p['name']?.toString() ?? '';
  final name = Uri.encodeComponent(rawName.isEmpty ? '$server:$port' : rawName);
  final network = (p['network']?.toString() ?? 'tcp').toLowerCase();
  final sni = (p['servername'] ?? p['sni'])?.toString() ?? '';
  final insecure = p['skip-cert-verify'] == true ? '&allowInsecure=1' : '';
  final alpn = p['alpn']?.toString();
  final fp = p['client-fingerprint']?.toString();

  String transportParams({String security = 'tls'}) {
    final b = StringBuffer('security=$security');
    if (sni.isNotEmpty) b.write('&sni=$sni');
    if (fp != null && fp.isNotEmpty) b.write('&fp=$fp');
    if (network == 'ws') {
      final ws = p['ws-opts'];
      final path = (ws is Map ? ws['path'] : p['ws-path'])?.toString() ?? '';
      final headers = ws is Map ? ws['headers'] : p['ws-headers'];
      final host = (headers is Map ? headers['Host'] : null)?.toString() ?? '';
      b.write('&type=ws');
      if (path.isNotEmpty) b.write('&path=${Uri.encodeComponent(path)}');
      if (host.isNotEmpty) b.write('&host=${Uri.encodeComponent(host)}');
    } else if (network == 'grpc') {
      final grpc = p['grpc-opts'];
      final service = (grpc is Map ? grpc['grpc-service-name'] : p['grpc-service-name'])?.toString() ?? '';
      b.write('&type=grpc');
      if (service.isNotEmpty) b.write('&serviceName=${Uri.encodeComponent(service)}');
    } else {
      b.write('&type=tcp');
    }
    if (alpn != null && alpn.isNotEmpty) b.write('&alpn=${Uri.encodeComponent(alpn)}');
    b.write(insecure);
    return b.toString();
  }

  switch (type) {
    case 'vless':
      final uuid = p['uuid']?.toString() ?? '';
      if (uuid.isEmpty) return null;
      final reality = p['reality-opts'];
      final security = reality is Map ? 'reality' : 'tls';
      final b = StringBuffer(transportParams(security: security));
      if (reality is Map) {
        final pbk = reality['public-key']?.toString() ?? '';
        final sid = reality['short-id']?.toString() ?? '';
        if (pbk.isNotEmpty) b.write('&pbk=$pbk');
        if (sid.isNotEmpty) b.write('&sid=$sid');
      }
      final flow = p['flow']?.toString() ?? '';
      if (flow.isNotEmpty) b.write('&flow=$flow');
      return 'vless://$uuid@$server:$port?$b#$name';

    case 'trojan':
      final password = p['password']?.toString() ?? '';
      if (password.isEmpty) return null;
      return 'trojan://$password@$server:$port?${transportParams(security: 'tls')}#$name';

    case 'ss':
      final cipher = p['cipher']?.toString() ?? '';
      final password = p['password']?.toString() ?? '';
      if (cipher.isEmpty || password.isEmpty) return null;
      final userinfo = base64Url
          .encode(utf8.encode('$cipher:$password'))
          .replaceAll('=', '');
      return 'ss://$userinfo@$server:$port#$name';

    case 'vmess':
      final uuid = p['uuid']?.toString() ?? '';
      if (uuid.isEmpty) return null;
      final ws = p['ws-opts'];
      final path = (ws is Map ? ws['path'] : p['ws-path'])?.toString() ?? '';
      final headers = ws is Map ? ws['headers'] : p['ws-headers'];
      final host = (headers is Map ? headers['Host'] : null)?.toString() ?? '';
      final json = jsonEncode({
        'v': '2',
        'ps': rawName,
        'add': server,
        'port': '$port',
        'id': uuid,
        'aid': '0',
        'scy': (p['cipher']?.toString().isNotEmpty ?? false) ? p['cipher'] : 'auto',
        'net': network,
        'type': 'none',
        'host': host,
        'path': path,
        'tls': (p['tls'] == true) ? 'tls' : '',
        'sni': sni,
      });
      final b64 = base64.encode(utf8.encode(json)).replaceAll('=', '');
      return 'vmess://$b64#$name';

    default:
      // hysteria2 / tuic / ssr 等：引擎认识但 UI 层暂不支持，明确跳过不静默混入。
      return null;
  }
}
