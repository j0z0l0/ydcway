import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'ctrl_secret.dart';

/// 出口信息，全部是连接后实测出来的，不做任何推算。
class ExitInfo {
  const ExitInfo({required this.ip, required this.country, required this.city, required this.isp});

  final String ip;
  final String country;
  final String city;
  final String isp;

  String get place => [country, city].where((e) => e.isNotEmpty).join(' · ');

  static const unknown = ExitInfo(ip: '', country: '', city: '', isp: '');
}

/// 一条节点的实测结果。ms 与 error 互斥：量到了给 ms，没量到给原因。
class NodeVerify {
  const NodeVerify(this.delayMs, this.error);

  final int? delayMs;
  final String? error;

  bool get ok {
    final ms = delayMs;
    return ms != null && ms > 0;
  }
}

/// 和引擎的本地控制口说话：测延迟、拿实时流量、通过引擎本身查出口、
/// 切换 select 组成员。全部是本机回环；控制口带安装期随机密钥
/// （[CtrlSecret]，引擎侧生成，Dart 只读）。
class EngineProbe {
  EngineProbe({this.controllerPort = 39090, this.mixedPort = 17890});

  final int controllerPort;
  final int mixedPort;

  /// 引擎里真正的节点代理组（select，全部节点都在里面）。切换与查询都走它。
  static const proxyGroup = 'PROXY';

  String get _base => 'http://127.0.0.1:$controllerPort';
  String? _secret;

  Future<String> _auth() async {
    final cached = _secret;
    if (cached != null) return cached;
    return _secret = await CtrlSecret.load();
  }

  Map<String, String> _headers(String secret) =>
      secret.isEmpty ? const {} : {'Authorization': 'Bearer $secret'};

  /// 上次成功的出口查询接口，下次先问它，省时间。
  int _exitProbe = 0;

  /// 控制口每秒推一次：up/down 是这一秒的增量，upTotal/downTotal 是从引擎启动算的总数。
  /// 用总数做差最稳，引擎重启归零时也能对上。
  int? _lastUpTotal;
  int? _lastDownTotal;

  Future<Map<String, dynamic>?> _getJson(String path, {Duration timeout = const Duration(seconds: 3)}) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(Uri.parse('$_base$path')).timeout(timeout);
      for (final e in _headers(await _auth()).entries) {
        req.headers.add(e.key, e.value);
      }
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) return null;
      final text = await res.transform(utf8.decoder).join().timeout(timeout);
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<int> _statusCode(String path, {Duration timeout = const Duration(seconds: 3)}) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(Uri.parse('$_base$path')).timeout(timeout);
      final res = await req.close().timeout(timeout);
      await res.drain<void>();
      return res.statusCode;
    } catch (_) {
      return 0;
    } finally {
      client.close(force: true);
    }
  }

  /// 供 e2e 验证：不带密钥的请求应被引擎拒绝（评估 08 E-2）。
  Future<bool> probeUnauthorized() async {
    final code = await _statusCode('/version');
    return code == 401 || code == 403;
  }

  /// 引擎里真正的节点代理名。优先读 select 组的当前选中；组不存在时
  /// （老内核/探针配置）退回扫描第一个节点型代理。
  Future<String?> currentProxyName() async {
    final group = await _getJson('/proxies/${Uri.encodeComponent(proxyGroup)}');
    final now = group?['now'];
    if (now is String && now.isNotEmpty) return now;
    return proxyName();
  }

  /// 兼容旧口径：扫到第一个节点型代理。探针配置（无 PROXY 组）用这条路径。
  Future<String?> proxyName() async {
    final map = await _getJson('/proxies');
    final proxies = map?['proxies'];
    if (proxies is! Map) return null;
    const nodeTypes = {'Vless', 'Vmess', 'Trojan', 'Ss', 'Hysteria2', 'Tuic', 'WireGuard'};
    for (final entry in proxies.entries) {
      final value = entry.value;
      if (value is Map && nodeTypes.contains(value['type'])) {
        return entry.key.toString();
      }
    }
    return null;
  }

  /// 控制口里已登记的节点数；实测前用它判断引擎是否已经就绪。
  Future<int> proxyCount() async {
    final map = await _getJson('/proxies');
    final proxies = map?['proxies'];
    if (proxies is! Map) return 0;
    const nodeTypes = {'Vless', 'Vmess', 'Trojan', 'Ss', 'Hysteria2', 'Tuic', 'WireGuard'};
    return proxies.values
        .where((v) => v is Map && nodeTypes.contains(v['type']))
        .length;
  }

  /// 指定名字测一次；实测一批节点时用，不走缓存。失败时给出可读原因
  /// （评估 10 C-1：失败不再静默丢，写回节点状态）。
  Future<NodeVerify> verifyOne(String name) async {
    final path = '/proxies/${Uri.encodeComponent(name)}'
        '/delay?timeout=5000&url=${Uri.encodeComponent('https://www.gstatic.com/generate_204')}';
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);
    try {
      final req = await client.getUrl(Uri.parse('$_base$path')).timeout(const Duration(seconds: 7));
      for (final e in _headers(await _auth()).entries) {
        req.headers.add(e.key, e.value);
      }
      final res = await req.close().timeout(const Duration(seconds: 7));
      final text = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) {
        return NodeVerify(null, _classify(text));
      }
      final map = jsonDecode(text);
      final ms = map is Map ? (map['delay'] as num?)?.toInt() : null;
      if (ms == null || ms <= 0) return const NodeVerify(null, '无响应');
      return NodeVerify(ms, null);
    } catch (e) {
      return NodeVerify(null, _classify(e.toString()));
    } finally {
      client.close(force: true);
    }
  }

  String _classify(String raw) {
    final text = raw.toLowerCase();
    if (text.contains('timeout') || text.contains('deadline')) return '超时';
    if (text.contains('refuse')) return '拒绝';
    if (text.contains('tls') || text.contains('certificate') || text.contains('handshake')) return '握手失败';
    if (text.contains('dns') || text.contains('resolve')) return '解析失败';
    return '不通';
  }

  /// 当前选中节点的实测延迟。
  Future<int?> delay() async {
    final name = await currentProxyName();
    if (name == null) return null;
    final v = await verifyOne(name);
    return v.delayMs;
  }

  /// 连接中切换节点：改 select 组成员，秒级生效，不断隧道（评估 10 C-5）。
  Future<bool> selectProxy(String name) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await client
          .openUrl('PUT', Uri.parse('$_base/proxies/${Uri.encodeComponent(proxyGroup)}'))
          .timeout(const Duration(seconds: 3));
      for (final e in _headers(await _auth()).entries) {
        req.headers.add(e.key, e.value);
      }
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({'name': name}));
      final res = await req.close().timeout(const Duration(seconds: 3));
      await res.drain<void>();
      return res.statusCode == 200 || res.statusCode == 204;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// 带宽实测：走混合口经代理拉 1MB，取 KB/s（评估 10 C-2）。
  /// 只在单节点引擎/当前连接的节点上使用才有意义——多节点配置里
  /// 流量走的是 MATCH 选中的线，不是你以为是的那条。
  Future<int?> downloadKbps({
    int bytes = 1 << 20,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..findProxy = (_) => 'PROXY 127.0.0.1:$mixedPort';
    try {
      final watch = Stopwatch()..start();
      final req = await client
          .getUrl(Uri.parse('https://speed.cloudflare.com/__down?bytes=$bytes'))
          .timeout(timeout);
      final res = await req.close().timeout(timeout);
      if (res.statusCode != 200) return null;
      var received = 0;
      await for (final chunk in res.timeout(timeout)) {
        received += chunk.length;
        if (received >= bytes) break;
      }
      watch.stop();
      final ms = watch.elapsedMilliseconds;
      if (received < bytes ~/ 4 || ms < 200) return null;
      return received * 1000 ~/ ms ~/ 1024;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// 流量每秒推一条，但给的是累计总数，这里换算成每秒增量再往外发。
  Stream<int> traffic() {
    final controller = StreamController<int>();
    WebSocket? socket;
    Timer? retry;

    Future<void> connect() async {
      if (controller.isClosed) return;
      try {
        socket = await WebSocket.connect(
          'ws://127.0.0.1:$controllerPort/traffic',
          headers: _headers(await _auth()),
        ).timeout(const Duration(seconds: 3));
        socket!.listen(
          (frame) {
            try {
              final map = jsonDecode(frame as String) as Map<String, dynamic>;
              final up = (map['up'] as num?)?.toInt() ?? 0;
              final down = (map['down'] as num?)?.toInt() ?? 0;
              final upTotal = (map['upTotal'] as num?)?.toInt();
              final downTotal = (map['downTotal'] as num?)?.toInt();
              int add;
              if (upTotal == null || downTotal == null) {
                // 老内核只给增量，直接累加。
                add = up + down;
              } else {
                final lu = _lastUpTotal;
                final ld = _lastDownTotal;
                if (lu == null || ld == null) {
                  add = 0; // 第一条只记基准，别把连之前跑过的流量算进来
                } else if (upTotal < lu || downTotal < ld) {
                  add = upTotal + downTotal; // 引擎重启，总数归零
                } else {
                  add = (upTotal - lu) + (downTotal - ld);
                }
                _lastUpTotal = upTotal;
                _lastDownTotal = downTotal;
              }
              if (add > 0 && !controller.isClosed) controller.add(add);
            } catch (_) {
              // 单帧坏掉就丢，不影响累计
            }
          },
          onDone: () {
            if (!controller.isClosed) retry = Timer(const Duration(seconds: 2), connect);
          },
          onError: (_) {
            if (!controller.isClosed) retry = Timer(const Duration(seconds: 2), connect);
          },
        );
      } catch (_) {
        if (!controller.isClosed) retry = Timer(const Duration(seconds: 2), connect);
      }
    }

    controller.onListen = () {
      _lastUpTotal = null;
      _lastDownTotal = null;
      connect();
    };
    controller.onCancel = () async {
      retry?.cancel();
      await socket?.close();
    };
    return controller.stream;
  }

  /// 让请求走引擎自己的代理口，这样拿到的就是真正的出口。
  /// 一个接口查不到就换下一个：免费节点常常某些接口不通，不能让首页一直显示「—」。
  Future<ExitInfo> exitInfo() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 5)
      ..findProxy = (_) => 'PROXY 127.0.0.1:$mixedPort';
    try {
      final order = <int>[
        _exitProbe,
        for (var i = 0; i < 3; i++)
          if (i != _exitProbe) i,
      ];
      for (final which in order) {
        final info = await _queryExit(which, client);
        if (info.ip.isNotEmpty) {
          _exitProbe = which;
          return info;
        }
      }
      return ExitInfo.unknown;
    } finally {
      client.close(force: true);
    }
  }

  /// 0 = ip-api（有城市和运营商）；1 = ipinfo；2 = api.ip.sb（兜底，字段少）。
  Future<ExitInfo> _queryExit(int which, HttpClient client) async {
    try {
      final Map<String, dynamic>? map = switch (which) {
        0 => await _getExitJson(
            client,
            'http://ip-api.com/json/?fields=status,country,city,isp,query',
          ),
        1 => await _getExitJson(client, 'https://ipinfo.io/json'),
        _ => await _getExitJson(client, 'https://api.ip.sb/geoip'),
      };
      if (map == null) return ExitInfo.unknown;
      if (which == 0) {
        if (map['status'] != 'success') return ExitInfo.unknown;
        return ExitInfo(
          ip: (map['query'] as String?) ?? '',
          country: (map['country'] as String?) ?? '',
          city: (map['city'] as String?) ?? '',
          isp: (map['isp'] as String?) ?? '',
        );
      }
      if (which == 1) {
        return ExitInfo(
          ip: (map['ip'] as String?) ?? '',
          country: (map['country'] as String?) ?? '',
          city: (map['city'] as String?) ?? '',
          isp: (map['org'] as String?) ?? '',
        );
      }
      return ExitInfo(
        ip: (map['ip'] as String?) ?? '',
        country: (map['country'] as String?) ?? '',
        city: (map['city'] as String?) ?? '',
        isp: (map['isp'] as String?) ?? '',
      );
    } catch (_) {
      return ExitInfo.unknown;
    }
  }

  Future<Map<String, dynamic>?> _getExitJson(HttpClient client, String url) async {
    final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 8));
    final res = await req.close().timeout(const Duration(seconds: 8));
    if (res.statusCode != 200) return null;
    final text = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 8));
    final decoded = jsonDecode(text);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  void reset() {
    _secret = null;
  }
}
