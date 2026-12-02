import 'dart:io' show Directory, File, Platform;

import 'package:flutter/services.dart';

import 'desktop_engine.dart';
import 'vpn_status.dart';

export 'vpn_status.dart';

/// Flutter 与原生之间唯一的门。
///
/// 手机版交给 VpnService（整机流量进隧道）；电脑版交给 DesktopEngine（系统代理
/// 指向本机端口，浏览器和常用软件自动跟着走）。两者对外是同一套调用。
class VpnBridge {
  static const _channel = MethodChannel('ydcway.vpn/probe');

  static bool get supported => Platform.isAndroid || Platform.isWindows;

  /// 与 [supported] 同义，但走实例：AppState 持有注入的 bridge，测试替身可以
  /// 覆盖成「能连」，不用把测试机的真实平台（CI 是 Linux）当业务条件。
  bool get platformSupported => supported;

  Future<bool> prepare() async {
    if (Platform.isWindows) {
      await DesktopEngine.instance.repairIfStale();
      return true;
    }
    try {
      final ok = await _channel.invokeMethod<bool>('prepare');
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  /// split：国内网站直连。电脑版由本类转发给桌面引擎，手机版随启动意图
  /// 交给 VPN 服务（引擎侧据此决定要不要加 CN 直连规则）。
  Future<bool> start(String links, {bool split = true}) async {
    if (Platform.isWindows) return DesktopEngine.instance.start(links, split: split);
    try {
      final ok = await _channel.invokeMethod<bool>('start', {
        'links': links,
        'split': split,
      });
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stop() async {
    if (Platform.isWindows) return DesktopEngine.instance.stop();
    try {
      await _channel.invokeMethod<bool>('stop');
    } catch (_) {
      // 停止失败不抛，下一次状态轮询会给出真实结果
    }
  }

  /// 只做实测：起一个不接管流量的临时引擎，量完就停。
  /// 桌面端直接驱动 DesktopEngine（评估 05 §2 的 P0：此前桌面走平台通道必败，
  /// 免费节点只过 TCP 试连就入库）；安卓端交给平台通道。
  Future<bool> probeStart(String links) async {
    if (!supported) return false;
    if (Platform.isWindows) return DesktopEngine.instance.startProbe(links);
    try {
      final ok = await _channel.invokeMethod<bool>('probeStart', {'links': links});
      return ok ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> probeStop() async {
    if (!supported) return;
    if (Platform.isWindows) return DesktopEngine.instance.stopProbe();
    try {
      await _channel.invokeMethod<bool>('probeStop');
    } catch (_) {
      // 停不掉就等下一次启动覆盖
    }
  }

  Future<VpnStatus> status() async {
    if (Platform.isWindows) return DesktopEngine.instance.status();
    try {
      final map = await _channel.invokeMapMethod<dynamic, dynamic>('status');
      if (map == null) return VpnStatus.idle;
      return VpnStatus.fromMap(map);
    } catch (_) {
      return VpnStatus.idle;
    }
  }
}

/// 本地存储：手机交给原生写一个 JSON 文件，电脑写在自己的用户目录里。
class NwStoreBridge {
  static const _channel = MethodChannel('ydcway.vpn/probe');
  static String? _memory;

  File? _desktopFile() {
    if (!Platform.isWindows) return null;
    final base = Platform.environment['LOCALAPPDATA'] ?? Directory.current.path;
    final sep = Platform.pathSeparator;
    final dir = Directory('$base${sep}ydcway');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}${sep}ydcway.json');
  }

  Future<String?> read() async {
    final desktop = _desktopFile();
    if (desktop != null) {
      try {
        if (desktop.existsSync()) {
          final text = await desktop.readAsString();
          if (text.trim().isNotEmpty) return text;
        }
        // 写盘中途被打断会留下空文件，翻一下上次的备份
        final bak = File('${desktop.path}.bak');
        if (bak.existsSync()) {
          final text = await bak.readAsString();
          if (text.trim().isNotEmpty) return text;
        }
      } catch (_) {
        // 文件坏了就当第一次用，界面上仍有节点可以重加
      }
      return _memory;
    }
    try {
      final text = await _channel.invokeMethod<String>('readStore');
      if (text != null) return text;
    } catch (_) {
      // 其它平台
    }
    return _memory;
  }

  Future<void> write(String text) async {
    _memory = text;
    final desktop = _desktopFile();
    if (desktop != null) {
      try {
        // 先写临时文件再换名：半路退出也不会把原文件截成空的。
        final tmp = File('${desktop.path}.tmp');
        await tmp.writeAsString(text, flush: true);
        if (desktop.existsSync()) {
          try {
            await desktop.copy('${desktop.path}.bak');
          } catch (_) {
            // 备份失败不影响这次保存
          }
        }
        await tmp.rename(desktop.path);
        return;
      } catch (_) {
        // 写盘失败就只留内存，不让保存把界面卡住
      }
    }
    try {
      await _channel.invokeMethod<bool>('writeStore', {'json': text});
    } catch (_) {
      // 无原生实现
    }
  }
}

/// 引擎当前版本的对外说法，用于设置页展示，不含构建细节。
String engineDisplayName(String? version) {
  if (version == null || version.isEmpty) return '未启动';
  return version;
}
