import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'models.dart';

/// 公开免费节点来源。
///
/// 只放「公开、无需登录」的订阅地址：抓到的内容就是普通分享链接，
/// 和我们自己从剪贴板粘贴的完全一样，来源等级固定「公开免费」。
class FreeNodeSource {
  const FreeNodeSource(this.name, this.url);

  final String name;
  final String url;
}

const freeNodeSources = <FreeNodeSource>[
  FreeNodeSource(
    'ermaozi/get_subscribe',
    'https://raw.githubusercontent.com/ermaozi/get_subscribe/main/subscribe/v2ray.txt',
  ),
  FreeNodeSource(
    'peasoft/NoMoreWalls',
    'https://raw.githubusercontent.com/peasoft/NoMoreWalls/master/list.txt',
  ),
  FreeNodeSource(
    'freefq/free',
    'https://raw.githubusercontent.com/freefq/free/master/v2',
  ),
  FreeNodeSource(
    'ripaojiedian/freenode',
    'https://raw.githubusercontent.com/ripaojiedian/freenode/main/sub',
  ),
];

/// raw.githubusercontent.com 在国内经常连不上，按这个顺序换镜像重试。
const _mirrors = <String>['', 'https://ghfast.top/', 'https://gh-proxy.com/'];

/// 单个来源最多收多少条、总共最多试多少条：宁可少而快，别让用户盯着转圈。
const _perSourceCap = 150;
const _totalCap = 300;

/// 一次「找节点」的结果。
class FreeNodeDiscovery {
  FreeNodeDiscovery({
    required this.sourcesOk,
    required this.sourcesTried,
    required this.candidates,
    required this.alive,
    this.fatal,
  });

  final int sourcesOk;
  final int sourcesTried;

  /// 去重后的候选条数（还没测通不通）。
  final int candidates;

  /// 真正连得上、可以直接用的节点。
  final List<NodeEntry> alive;

  /// 一个来源都没抓到时的原因，用来给用户看人话。
  final String? fatal;
}

/// 从所有公开来源抓链接 → 去重 → 逐个试连 → 返回能用的。
///
/// 只在前台调用（用户点了才跑），不做后台轮询：公开节点本身不稳，
/// 后台反复拉既费流量也容易被源站限流。
Future<FreeNodeDiscovery> discoverFreeNodes({
  void Function(String message)? onProgress,
  int limit = 40,
  Duration fetchTimeout = const Duration(seconds: 12),
  Duration probeTimeout = const Duration(seconds: 2),
  int concurrency = 14,
}) async {
  final seen = <String>{};
  final candidates = <NodeEntry>[];
  final tried = freeNodeSources.length;

  onProgress?.call('正在从 $tried 个公开来源取节点…');
  final bodies = await Future.wait(
    freeNodeSources.map((s) => fetchSourceBody(s.url, fetchTimeout)),
  );
  // 有回应的来源按「拿到了正文」算，别被后面的数量上限影响统计。
  final ok = bodies.where((b) => b != null).length;
  for (var index = 0; index < bodies.length; index++) {
    final body = bodies[index];
    if (body == null) {
      onProgress?.call('${freeNodeSources[index].name}：没连上，跳过');
      continue;
    }
    var fresh = 0;
    for (final link in extractLinks(body)) {
      final node = NodeEntry.parse(link, id: 'tmp_${candidates.length}');
      if (node == null) continue; // vmess（base64）留给引擎，界面暂不解析
      final key = '${node.host}:${node.port}';
      if (!seen.add(key)) continue;
      node.name = _cleanName(node);
      if (fresh >= _perSourceCap) break; // 单个来源别一家独大
      candidates.add(node);
      fresh++;
    }
    onProgress?.call('${freeNodeSources[index].name}：新增 $fresh 条候选');
    if (candidates.length >= _totalCap) break; // 够试了，别让用户等太久
  }

  if (candidates.isEmpty) {
    return FreeNodeDiscovery(
      sourcesOk: ok,
      sourcesTried: tried,
      candidates: 0,
      alive: const [],
      fatal: ok == 0 ? '几个公开来源都没连上，换个网络或稍后再试' : '来源里没有能直接用的节点',
    );
  }

  onProgress?.call('找到 ${candidates.length} 条，正在试连…');

  final alive = <NodeEntry>[];
  for (var start = 0; start < candidates.length; start += concurrency) {
    final batch = candidates.skip(start).take(concurrency).toList();
    final results = await Future.wait(
      batch.map((n) => _reachable(n.host, n.port, probeTimeout)),
    );
    for (var i = 0; i < batch.length; i++) {
      if (results[i]) alive.add(batch[i]);
    }
    onProgress?.call('试连 ${start + batch.length}/${candidates.length}，可用 ${alive.length} 条');
    if (alive.length >= limit) break;
  }

  return FreeNodeDiscovery(
    sourcesOk: ok,
    sourcesTried: tried,
    candidates: candidates.length,
    alive: alive,
  );
}

/// 公开来源的备注常是「🇸🇬_SG_新加坡_IPV4 (5)」这种机器味，列表里换成「新加坡 · 主机」。
String _cleanName(NodeEntry node) {
  final raw = node.name.trim();
  final messy = RegExp(
    r'[\u{1F1E6}-\u{1F1FF}]|_|IPV4|IPV6|免费|付费',
    unicode: true,
    caseSensitive: false,
  ).hasMatch(raw);
  final host = _shortHost(node.host);
  final fallback = '${node.regionLabel} · $host';
  if (raw.isEmpty || raw == '${node.host}:${node.port}' || messy) return fallback;
  return raw.length > 18 ? raw.substring(0, 18) : raw;
}

/// 机器生成的长域名对用户没意义，只留最后两段（如 lucity.app）。
String _shortHost(String host) {
  final isIp = RegExp(r'^[0-9.]+$').hasMatch(host);
  if (!isIp && host.contains('.')) {
    final parts = host.split('.');
    final tail = '${parts[parts.length - 2]}.${parts.last}';
    if (tail.length <= 20) return tail;
  }
  return host.length > 16 ? '${host.substring(0, 16)}…' : host;
}

/// 从订阅正文里抠出分享链接。正文可能是明文，也可能是整段 base64。
List<String> extractLinks(String body) {
  var text = body;
  if (!text.contains('://')) {
    final decoded = _tryBase64(text);
    if (decoded != null) text = decoded;
  }
  final pattern = RegExp(r'''(?:vless|vmess|trojan|ss)://[^\s"'<>`]+''');
  final out = <String>[];
  final seen = <String>{};
  for (final match in pattern.allMatches(text)) {
    var link = match.group(0)!;
    link = link.replaceAll(RegExp(r'[),;]+$'), '');
    if (seen.add(link)) out.add(link);
  }
  return out;
}

String? _tryBase64(String raw) {
  final compact = raw.replaceAll(RegExp(r'\s+'), '');
  if (compact.length < 16) return null;
  final padded = compact.padRight((compact.length + 3) ~/ 4 * 4, '=');
  try {
    final decoded = utf8.decode(base64.decode(padded), allowMalformed: true);
    return decoded.contains('://') ? decoded : null;
  } catch (_) {
    return null;
  }
}

/// 抓一个来源的正文：直连和镜像同时发，谁先回用谁。
/// 公开出来只是为了能单独验证抓取链路，App 里请走 [discoverFreeNodes]。
Future<String?> fetchSourceBody(String url, Duration timeout) async {
  // 直连和镜像一起发，谁先回用谁：串行重试会让用户干等一分钟以上。
  final completer = Completer<String?>();
  var pending = _mirrors.length;
  for (final prefix in _mirrors) {
    final target = prefix.isEmpty ? url : '$prefix$url';
    unawaited(
      _get(target, timeout).then((body) {
        if (body != null && body.trim().isNotEmpty) {
          if (!completer.isCompleted) completer.complete(body);
        }
      }).whenComplete(() {
        pending--;
        if (pending == 0 && !completer.isCompleted) completer.complete(null);
      }),
    );
  }
  // 外层再兜一道：镜像连着不放（不收也不关）时也不能把界面卡住。
  return completer.future.timeout(
    timeout + const Duration(seconds: 2),
    onTimeout: () => null,
  );
}

Future<String?> _get(String url, Duration timeout) async {
  try {
    return await _getInner(url, timeout).timeout(timeout + const Duration(seconds: 2));
  } catch (_) {
    return null;
  }
}

Future<String?> _getInner(String url, Duration timeout) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    final request = await client.getUrl(Uri.parse(url)).timeout(timeout);
    request.headers.set(HttpHeaders.userAgentHeader, 'ydcway/1.0');
    final response = await request.close().timeout(timeout);
    if (response.statusCode != 200) return null;
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(timeout)) {
      builder.add(chunk);
    }
    return utf8.decode(builder.takeBytes(), allowMalformed: true);
  } catch (_) {
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<bool> _reachable(String host, int port, Duration timeout) async {
  try {
    final socket = await Socket.connect(host, port, timeout: timeout);
    socket.destroy();
    return true;
  } catch (_) {
    return false;
  }
}
