import 'package:flutter_test/flutter_test.dart';

import 'package:ydcway/engine/engine_probe.dart';
import 'package:ydcway/engine/vpn_bridge.dart';

/// 平台通道替身：记录调用，不碰真实系统。
class FakeVpnBridge extends VpnBridge {
  final List<Map<String, Object?>> starts = [];

  bool started = false;
  bool stopped = false;

  /// 替身永远「能连」：CI 跑在 Linux 上，真实平台判定会走到「这台设备不支持」。
  @override
  bool get platformSupported => true;

  @override
  Future<bool> prepare() async => true;

  @override
  Future<bool> start(String links, {bool split = true}) async {
    started = true;
    starts.add({'links': links, 'split': split});
    return true;
  }

  @override
  Future<void> stop() async {
    stopped = true;
  }

  @override
  Future<VpnStatus> status() async {
    // stop() 之后返回空闲，模拟真实引擎：断开指令已执行，状态机回到未连接
    if (stopped) return VpnStatus.idle;
    return const VpnStatus(
      state: 'established',
      fd: 3,
      error: null,
      connectedSeconds: 1,
      engineState: 'running',
      engineError: null,
      engineVersion: 'test',
      establishCount: 1,
    );
  }
}

/// 探测替身：不连网，什么都不做。
class FakeEngineProbe extends EngineProbe {}

/// 本地存储替身：把写过的 JSON 记下来，测试能断言「设置真的存进去了」。
class FakeStoreBridge extends NwStoreBridge {
  final List<String> written = [];

  @override
  Future<String?> read() async => null;

  @override
  Future<void> write(String text) async {
    written.add(text);
  }
}
