/// 构建信息。打包脚本经 `--dart-define` 注入；直接 `flutter run` / `flutter test`
/// 时没有注入，显示「开发版」，避免把编译期常量写死在两处。
const String nwAppVersion = String.fromEnvironment('NW_VERSION', defaultValue: 'dev');
const String nwBuildTag = String.fromEnvironment('NW_BUILD', defaultValue: '');

/// 设置页「版本」一栏的展示值。
String get nwVersionLabel {
  if (nwAppVersion == 'dev') return '开发版';
  return nwBuildTag.isEmpty ? nwAppVersion : '$nwAppVersion · $nwBuildTag';
}
