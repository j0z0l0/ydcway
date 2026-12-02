import 'models.dart';
import '../engine/engine_probe.dart';
import '../engine/vpn_bridge.dart';
import '../state/app_state.dart';

/// 开发预览用样本数据：只在 `--dart-define=NW_DEMO=1` 时注入，正式包永远走空数据。
/// 用途：没有真机时，在桌面端把列表、记录、柱图这些"有数据才会出现"的版式看一遍。
NwData buildDemoData(DateTime now) {
  final eons = NodeEntry.parse(
    'vless://00000000-0000-4000-8000-000000000001@192.0.2.11:443'
    '?security=reality&sni=www.apple.com&type=tcp#日本 · 东京 01',
    id: 'demo-1',
  )!;
  final tokyo = NodeEntry.parse(
    'vless://00000000-0000-4000-8000-000000000002@198.51.100.22:443'
    '?security=tls&sni=cdn.example.jp&type=ws&path=%2Fws#日本 · 大阪 02',
    id: 'demo-2',
  )!;
  final sg = NodeEntry.parse(
    'vless://00000000-0000-4000-8000-000000000003@203.0.113.33:8443'
    '?security=tls&sni=sg.example.net&type=ws&path=%2Fsg#新加坡 03',
    id: 'demo-3',
  )!;

  eons.delayMs = 63;
  eons.favorite = true;
  tokyo.delayMs = 88;
  sg.delayMs = 142;
  final nodes = [eons, tokyo, sg];

  final sessions = [
    SessionRecord(
      nodeName: '日本 · 东京 01',
      regionKey: 'jp',
      startedAt: now.subtract(const Duration(hours: 3, minutes: 12)),
      endedAt: now.subtract(const Duration(hours: 2, minutes: 20)),
      bytes: 1_182_000_000,
    ),
    SessionRecord(
      nodeName: '日本 · 大阪 02',
      regionKey: 'jp',
      startedAt: now.subtract(const Duration(hours: 1, minutes: 48)),
      endedAt: now.subtract(const Duration(minutes: 40)),
      bytes: 612_000_000,
    ),
    SessionRecord(
      nodeName: '新加坡 03',
      regionKey: 'sg',
      startedAt: now.subtract(const Duration(minutes: 32)),
      endedAt: now.subtract(const Duration(minutes: 6)),
      bytes: 88_000_000,
      clean: false,
    ),
  ];

  // 「今日」按真实日期落桶：截图和预览都在今天看，不能因为样本时间固定就显示 0。
  final daily = <String, int>{NwData.dayKey(DateTime.now()): 1_882_000_000};
  final hourly = <String, int>{};
  // 按小时铺出高低起伏，柱子才看得出形状。
  // 日期和小时都跟着真实的现在走：柱图只画最近十个小时，写死时间会让柱子跑出窗口。
  const shape = [0.05, 0.12, 0.08, 0.22, 0.35, 0.28, 0.62, 0.9, 0.74, 0.44];
  final real = DateTime.now();
  final startHour = real.hour - shape.length + 1;
  for (var i = 0; i < shape.length; i++) {
    final t = DateTime(
      real.year,
      real.month,
      real.day,
      startHour + i,
      20,
    );
    hourly[NwData.hourKey(t)] = (495_000_000 * shape[i]).round();
  }

  return NwData(
    nodes: nodes,
    sessions: sessions,
    daily: daily,
    hourly: hourly,
    currentNodeId: nodes.first.id,
  );
}

/// 把样本数据灌进一个 AppState，给桌面预览和 golden 截图共用。
void seedDemoInto(AppState state, {DateTime? now}) {
  final t = now ?? DateTime.now();
  state.data = buildDemoData(t);
  state.status = const VpnStatus(
    state: 'running',
    fd: 1,
    error: null,
    connectedSeconds: 754,
    engineState: 'running',
    engineError: null,
    engineVersion: 'mihomo 1.19.34',
    establishCount: 1,
  );
  state.delayMs = 63;
  state.sessionBytes = 1_882_000_000;
  state.exit = const ExitInfo(
    ip: '192.0.2.11',
    country: '日本',
    city: '东京',
    isp: 'Example Telecom (fictional)',
  );
  state.loaded = true;
}
