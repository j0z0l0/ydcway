import 'dart:convert';

/// 一个节点。只保存用户自己的链接，不联网、不写日志。
class NodeEntry {
  NodeEntry({
    required this.id,
    required this.name,
    required this.raw,
    required this.host,
    required this.port,
    required this.protocol,
    required this.regionKey,
    this.favorite = false,
    this.lastUsedAt,
    this.delayMs,
    this.sourceId = 'manual',
    DateTime? addedAt,
    this.lastTestAt,
    this.lastResult,
    this.downloadKbps,
    this.missing = false,
  }) : addedAt = addedAt ?? DateTime.now();

  final String id;
  String name;
  String raw;
  final String host;
  final int port;
  final String protocol;
  final String regionKey;
  bool favorite;
  DateTime? lastUsedAt;

  /// 最近一次实测的毫秒数。落盘保存，下次打开列表还能看到上次的数字，
  /// 但只有真正连上并测过才会更新，不用“推算”。
  int? delayMs;

  /// 来源：'manual' 手动粘贴 / 'free' 内置公开源 / '<订阅id>'。
  String sourceId;

  /// 加入时间；来源分组与去重兜底用。
  DateTime addedAt;

  /// 最近一次「实测」的时间与结论（'ok' / 'dead'）。超 24 小时视为没测过。
  DateTime? lastTestAt;
  String? lastResult;

  /// 最近一次带宽实测（KB/s）。只在节点详情里主动测，不做批量。
  int? downloadKbps;

  /// 来源刷新后在这条订阅里找不到了。只标记不删除，可恢复。
  bool missing;

  /// 排进了自动实测、但这轮还没轮到（连接中先攒着，或超出单轮上限）。
  /// 只活在内存里、不落盘：重启后没结果的节点本来就会重新排一次。
  bool pendingProbe = false;

  /// 列表四态：失效 / 未测 / 快 / 可用 / 不稳。
  String get qualityLabel {
    if (lastResult == 'dead' || missing) return '失效';
    final ms = delayMs;
    if (ms == null) return '未测';
    if (ms < 300) return '快';
    if (ms < 1000) return '可用';
    return '不稳';
  }

  /// 测试结果是否已过期（评估 10 C-3：超过一天不当作「测过」）。
  bool get testStale {
    final t = lastTestAt;
    if (t == null) return true;
    return DateTime.now().difference(t) > const Duration(hours: 24);
  }

  /// 排序/兜底用的有效延迟：过期按没测处理。
  int? get effectiveDelayMs => testStale ? null : delayMs;

  String get regionLabel => regionLabels[regionKey] ?? '其他';

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'raw': raw,
    'host': host,
    'port': port,
    'protocol': protocol,
    'region': regionKey,
    'favorite': favorite,
    'lastUsedAt': lastUsedAt?.toIso8601String(),
    'delayMs': delayMs,
    'source': sourceId,
    'addedAt': addedAt.toIso8601String(),
    'lastTestAt': lastTestAt?.toIso8601String(),
    'lastResult': lastResult,
    'downloadKbps': downloadKbps,
    'missing': missing,
  };

  static NodeEntry fromJson(Map<String, dynamic> json) => NodeEntry(
    id: json['id'] as String,
    name: (json['name'] as String?)?.trim().isNotEmpty == true
        ? json['name'] as String
        : '未命名节点',
    raw: json['raw'] as String,
    host: (json['host'] as String?) ?? '',
    port: (json['port'] as int?) ?? 0,
    protocol: (json['protocol'] as String?) ?? '',
    regionKey: (json['region'] as String?) ?? 'other',
    favorite: json['favorite'] == true,
    lastUsedAt: DateTime.tryParse((json['lastUsedAt'] as String?) ?? ''),
    delayMs: (json['delayMs'] as num?)?.toInt(),
    sourceId: (json['source'] as String?) ?? 'manual',
    addedAt: DateTime.tryParse((json['addedAt'] as String?) ?? '') ?? DateTime.now(),
    lastTestAt: DateTime.tryParse((json['lastTestAt'] as String?) ?? ''),
    lastResult: json['lastResult'] as String?,
    downloadKbps: (json['downloadKbps'] as num?)?.toInt(),
    missing: json['missing'] == true,
  );

  /// 从分享链接解析。解析不出主机或端口就返回 null，让调用方提示用户。
  static NodeEntry? parse(String raw, {required String id}) {
    final link = raw.trim();
    final scheme = link.split('://').first.toLowerCase();
    if (!link.contains('://')) return null;

    final body = link.substring(link.indexOf('://') + 3);
    final withoutFragment = body.split('#').first;
    // 分享链接里的备注有可能是原文（带中文），也有可能是百分号编码。
    // 直接 decode 遇到原文中文会抛 Illegal percent encoding，用户粘一条正常链接就整页崩。
    final fragment = body.contains('#')
        ? _decode(body.split('#').last)
        : '';
    final head = withoutFragment.split('?').first;

    String host = '';
    int port = 0;
    if (scheme == 'vmess') {
      // vmess 是 base64 的 JSON（v2ray N 格式）：add/port/ps 之外的字段
      // 引擎认识就行，界面只取主机、端口和备注。
      final b64Body = withoutFragment;
      try {
        final decoded = utf8.decode(base64.decode(_padBase64(b64Body)), allowMalformed: true);
        final map = jsonDecode(decoded);
        if (map is! Map) return null;
        final add = (map['add'] ?? '').toString();
        final p = int.tryParse((map['port'] ?? '').toString()) ?? 0;
        if (add.isEmpty || p == 0) return null;
        final ps = (map['ps'] ?? '').toString().trim();
        return NodeEntry(
          id: id,
          name: ps.isNotEmpty ? ps : '$add:$p',
          raw: link,
          host: add,
          port: p,
          protocol: 'VMESS',
          regionKey: regionOf('$ps $add'),
        );
      } catch (_) {
        return null;
      }
    }
    final at = head.lastIndexOf('@');
    if (at < 0) return null;
    final hostPort = head.substring(at + 1);
    if (hostPort.startsWith('[')) {
      final end = hostPort.indexOf(']');
      if (end < 0) return null;
      host = hostPort.substring(1, end);
      final rest = hostPort.substring(end + 1);
      port = int.tryParse(rest.replaceAll(':', '')) ?? 0;
    } else {
      final parts = hostPort.split(':');
      if (parts.length < 2) return null;
      host = parts.first;
      port = int.tryParse(parts[1]) ?? 0;
    }
    if (host.isEmpty || port == 0) return null;

    final name = fragment.isNotEmpty
        ? fragment.trim()
        : '$host:$port';
    return NodeEntry(
      id: id,
      name: name,
      raw: link,
      host: host,
      port: port,
      protocol: scheme.toUpperCase(),
      regionKey: regionOf('$name $host'),
    );
  }

  static String _decode(String value) {
    try {
      return Uri.decodeComponent(value);
    } on ArgumentError {
      return value;
    } on FormatException {
      return value;
    }
  }

  /// base64 补齐 padding；vmess 链接常被剪成不带 = 的形态。
  static String _padBase64(String raw) {
    final compact = raw.replaceAll(RegExp(r'\s+'), '');
    return compact.padRight((compact.length + 3) ~/ 4 * 4, '=');
  }

  static String regionOf(String text) {
    const table = <String, List<String>>{
      'jp': ['日本', '东京', '大阪', '东京都', 'jp', 'japan', 'tokyo', 'osaka'],
      'sg': ['新加坡', '狮城', 'sg', 'singapore'],
      'hk': ['香港', 'hk', 'hongkong', 'hong kong'],
      'tw': ['台湾', '台北', 'tw', 'taiwan', 'taipei'],
      'kr': ['韩国', '首尔', 'kr', 'korea', 'seoul'],
      'us': ['美国', '洛杉矶', '圣何塞', '硅谷', 'us', 'united states', 'los angeles', 'seattle'],
      'de': ['德国', '法兰克福', 'de', 'germany', 'frankfurt'],
      'gb': ['英国', '伦敦', 'gb', 'uk', 'london'],
    };
    final lower = text.toLowerCase();
    for (final entry in table.entries) {
      for (final word in entry.value) {
        if (lower.contains(word)) return entry.key;
      }
    }
    return 'other';
  }
}

const regionLabels = <String, String>{
  'jp': '日本',
  'sg': '新加坡',
  'hk': '香港',
  'tw': '台湾',
  'kr': '韩国',
  'us': '美国',
  'de': '德国',
  'gb': '英国',
  'other': '其他',
};

/// 一条订阅来源（评估 06 §4）。凭据（URL 里的 token）明文存本地是
/// 已知取舍：凭据存本机私有目录，尚未迁入系统凭据保护（Android Keystore / DPAPI）。
class SubRecord {
  SubRecord({
    required this.id,
    required this.name,
    required this.url,
    this.enabled = true,
    this.lastFetchedAt,
    this.lastOk = true,
    this.lastMessage = '',
    this.lastContentHash = '',
    this.autoRefreshMinutes = 0,
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;
  String name;
  String url;
  bool enabled;

  DateTime? lastFetchedAt;
  bool lastOk;
  String lastMessage;

  /// 上一次成功拉到的内容指纹；没变就跳过解析，省流量也省时。
  String lastContentHash;

  /// 前台自动刷新间隔（分钟）。0 = 只手动刷；不做后台轮询（ADR-004）。
  int autoRefreshMinutes;

  final DateTime createdAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'url': url,
    'enabled': enabled,
    'lastFetchedAt': lastFetchedAt?.toIso8601String(),
    'lastOk': lastOk,
    'lastMessage': lastMessage,
    'lastContentHash': lastContentHash,
    'autoRefreshMinutes': autoRefreshMinutes,
    'createdAt': createdAt.toIso8601String(),
  };

  static SubRecord fromJson(Map<String, dynamic> j) => SubRecord(
    id: j['id'] as String,
    name: (j['name'] as String?) ?? '订阅',
    url: (j['url'] as String?) ?? '',
    enabled: j['enabled'] != false,
    lastFetchedAt: DateTime.tryParse((j['lastFetchedAt'] as String?) ?? ''),
    lastOk: j['lastOk'] != false,
    lastMessage: (j['lastMessage'] as String?) ?? '',
    lastContentHash: (j['lastContentHash'] as String?) ?? '',
    autoRefreshMinutes: (j['autoRefreshMinutes'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.tryParse((j['createdAt'] as String?) ?? '') ?? DateTime.now(),
  );
}

/// 节点去重键：同入口不同协议/凭据不算同一条（评估 05 §1 ⑦）。
String nodeDedupKey(NodeEntry n) => '${n.protocol.toLowerCase()}|${n.host}|${n.port}';

/// 一次连接的流水，只存本地。
class SessionRecord {
  SessionRecord({
    required this.nodeName,
    required this.regionKey,
    required this.startedAt,
    required this.endedAt,
    required this.bytes,
    this.clean = true,
  });

  final String nodeName;
  final String regionKey;
  final DateTime startedAt;
  final DateTime endedAt;
  final int bytes;

  /// false 表示这次是意外断开（引擎报错或系统回收）。
  final bool clean;

  Duration get duration => endedAt.difference(startedAt);

  Map<String, dynamic> toJson() => {
    'node': nodeName,
    'region': regionKey,
    'start': startedAt.toIso8601String(),
    'end': endedAt.toIso8601String(),
    'bytes': bytes,
    'clean': clean,
  };

  static SessionRecord fromJson(Map<String, dynamic> j) => SessionRecord(
    nodeName: (j['node'] as String?) ?? '未知节点',
    regionKey: (j['region'] as String?) ?? 'other',
    startedAt: DateTime.tryParse((j['start'] as String?) ?? '') ?? DateTime.now(),
    endedAt: DateTime.tryParse((j['end'] as String?) ?? '') ?? DateTime.now(),
    bytes: (j['bytes'] as int?) ?? 0,
    clean: j['clean'] != false,
  );
}

/// 本地全部数据。一个文件，一份快照，读失败就当空。
class NwData {
  NwData({
    List<NodeEntry>? nodes,
    List<SessionRecord>? sessions,
    List<SubRecord>? subscriptions,
    Map<String, int>? daily,
    Map<String, int>? hourly,
    this.currentNodeId,
    this.smartSplit = true,
  }) : nodes = nodes ?? [],
       sessions = sessions ?? [],
       subscriptions = subscriptions ?? [],
       daily = daily ?? {},
       hourly = hourly ?? {};

  final List<NodeEntry> nodes;
  final List<SessionRecord> sessions;

  /// 订阅来源（B-1）。缺省空，旧数据文件无此字段，向后兼容。
  final List<SubRecord> subscriptions;
  final Map<String, int> daily;

  /// 按小时累计，键是 2026-11-18T14，用来画今日用量柱图。
  final Map<String, int> hourly;
  String? currentNodeId;

  /// 国内网站直连：开着时国内域名与国内 IP 不走节点，其余才走。
  /// 两个平台都支持；旧数据文件里没有这一项时按「开」处理。
  bool smartSplit;

  static NwData empty() => NwData();

  NodeEntry? get currentNode {
    for (final n in nodes) {
      if (n.id == currentNodeId) return n;
    }
    return null;
  }

  int todayBytes([DateTime? now]) {
    final key = dayKey(now ?? DateTime.now());
    return daily[key] ?? 0;
  }

  void addBytes(int bytes, {DateTime? now}) {
    if (bytes <= 0) return;
    final t = now ?? DateTime.now();
    final key = dayKey(t);
    daily[key] = (daily[key] ?? 0) + bytes;
    final hKey = hourKey(t);
    hourly[hKey] = (hourly[hKey] ?? 0) + bytes;
    _pruneHourly(t);
  }

  /// 只留最近三天的按小时数据，文件不会越用越大。
  void _pruneHourly(DateTime now) {
    if (hourly.length <= 96) return;
    final keep = <String, int>{};
    for (var i = 0; i < 72; i++) {
      final key = hourKey(now.subtract(Duration(hours: i)));
      final v = hourly[key];
      if (v != null) keep[key] = v;
    }
    hourly
      ..clear()
      ..addAll(keep);
  }

  /// 从当天 0 点开始，每小时一格。
  List<int> todayHourly([DateTime? now]) {
    final t = now ?? DateTime.now();
    final base = DateTime(t.year, t.month, t.day);
    return List<int>.generate(24, (i) {
      return hourly[hourKey(base.add(Duration(hours: i)))] ?? 0;
    });
  }

  static String dayKey(DateTime t) =>
      '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

  static String hourKey(DateTime t) => '${dayKey(t)}T${t.hour.toString().padLeft(2, '0')}';

  Map<String, dynamic> toJson() => {
    'version': 2,
    'nodes': nodes.map((e) => e.toJson()).toList(),
    'sessions': sessions.take(200).map((e) => e.toJson()).toList(),
    'subs': subscriptions.map((e) => e.toJson()).toList(),
    'daily': daily,
    'hourly': hourly,
    'current': currentNodeId,
    'smartSplit': smartSplit,
  };

  String encode() => jsonEncode(toJson());

  static NwData decode(String? text) {
    if (text == null || text.trim().isEmpty) return NwData.empty();
    try {
      final map = jsonDecode(text) as Map<String, dynamic>;
      return NwData(
        nodes: (map['nodes'] as List? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(NodeEntry.fromJson)
            .toList(),
        sessions: (map['sessions'] as List? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(SessionRecord.fromJson)
            .toList(),
        subscriptions: (map['subs'] as List? ?? [])
            .whereType<Map<String, dynamic>>()
            .map(SubRecord.fromJson)
            .toList(),
        daily: (map['daily'] as Map?)?.map(
          (k, v) => MapEntry(k.toString(), (v as num).toInt()),
        ),
        hourly: (map['hourly'] as Map?)?.map(
          (k, v) => MapEntry(k.toString(), (v as num).toInt()),
        ),
        currentNodeId: map['current'] as String?,
        smartSplit: map['smartSplit'] as bool? ?? true,
      );
    } catch (_) {
      return NwData.empty();
    }
  }
}

/// 把字节写成界面上的样子：不到 1 MB 用 KB，不到 1 GB 用 MB。
String formatBytes(int bytes) {
  if (bytes <= 0) return '0 GB';
  const kb = 1024.0;
  if (bytes < kb) return '$bytes B';
  if (bytes < kb * 1024) return '${(bytes / kb).toStringAsFixed(0)} KB';
  if (bytes < kb * kb * 1024) return '${(bytes / kb / kb).toStringAsFixed(2)} MB';
  return '${(bytes / kb / kb / kb).toStringAsFixed(2)} GB';
}

String formatDuration(Duration d) {
  final h = d.inHours.toString().padLeft(2, '0');
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$h:$m:$s';
}

String formatShortDuration(Duration d) {
  if (d.inHours > 0) return '${d.inHours} 小时 ${d.inMinutes % 60} 分';
  if (d.inMinutes > 0) return '${d.inMinutes} 分钟';
  return '${d.inSeconds} 秒';
}
