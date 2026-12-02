import 'dart:io' show Directory, File, Platform;

/// 引擎控制口（127.0.0.1:39090）的本地密钥。
///
/// 密钥由引擎侧生成（Go 首次建配置时随机生成落盘），Dart 只读不写，
/// 两边永远一致。文件都在应用私有目录：
/// - 桌面 `%LOCALAPPDATA%/ydcway/engine/ctrl_secret.txt`（nwcfg -secret-file）
/// - 安卓 `/data/data/com.aiydc.ydcway/files/ctrl_secret.txt`（gomobile 侧生成）
///
/// 没有文件时返回空串——那时引擎必然也还没起来，控制口本来就不存在。
class CtrlSecret {
  CtrlSecret._();

  static String? _cached;

  static String? _path() {
    if (Platform.isWindows) {
      final base = Platform.environment['LOCALAPPDATA'] ?? Directory.current.path;
      final sep = Platform.pathSeparator;
      return '$base${sep}ydcway${sep}engine${sep}ctrl_secret.txt';
    }
    if (Platform.isAndroid) {
      return '/data/data/com.aiydc.ydcway/files/ctrl_secret.txt';
    }
    return null;
  }

  /// 读取密钥（只读）。引擎启动后文件必然存在；每次读盘很便宜，但缓存一层。
  static Future<String> load() async {
    final cached = _cached;
    if (cached != null) return cached;
    final path = _path();
    if (path == null) return '';
    try {
      final f = File(path);
      if (f.existsSync()) {
        final s = f.readAsStringSync().trim();
        return _cached = (s.length >= 16 ? s : '');
      }
    } catch (_) {
      // 读不到就按无密钥处理；引擎没起时控制口也不存在，不会真的发请求
    }
    return _cached = '';
  }

  /// 测试用：清掉缓存。
  static void reset() => _cached = null;
}
