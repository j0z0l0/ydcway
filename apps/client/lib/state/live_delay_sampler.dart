import 'dart:async';

/// 连接中「正在用的这条」的实时延迟。
///
/// 走的是已经在跑的引擎自己的控制口（`/proxies/{name}/delay`），不另起引擎、
/// 不占新端口、不动现有隧道——所以连接期间随时能测，和批量实测（临时引擎，
/// 与连接互斥）是两条完全独立的路。
///
/// 起来先立刻测一次（刚连上节点行就该从「待测」变成数字），之后按
/// [interval] 跟一次。单次测不出来只影响这一次，绝不影响连接本身。
class LiveDelaySampler {
  LiveDelaySampler({
    required this.sample,
    required this.onDelay,
    this.interval = const Duration(seconds: 30),
  });

  /// 量一次当前节点的延迟；量不到给 null。
  final Future<int?> Function() sample;

  /// 量到了就回调（毫秒）。
  final void Function(int ms) onDelay;

  final Duration interval;

  Timer? _timer;
  bool _inFlight = false;

  /// 只有 [stop] 之后才置 true：断开之后落地的结果不再写回（怕写到别的节点上）。
  bool _stopped = false;

  bool get running => _timer != null;

  /// 立刻补测一次。上一轮还没回来就跳过，不排队。
  Future<void> sampleOnce() async {
    if (_inFlight) return;
    _inFlight = true;
    try {
      final ms = await sample();
      if (_stopped) return;
      if (ms != null && ms > 0) onDelay(ms);
    } catch (_) {
      // 这一次没量到就等下一轮，连接本身不受影响。
    } finally {
      _inFlight = false;
    }
  }

  /// 开始跟：先把节奏挂上，再立刻测一次（首测慢也不会拖住节奏）。
  Future<void> start({bool immediate = true}) async {
    _timer?.cancel();
    _stopped = false;
    _timer = Timer.periodic(interval, (_) => unawaited(sampleOnce()));
    if (immediate) await sampleOnce();
  }

  void stop() {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
  }
}
