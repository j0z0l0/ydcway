import 'package:ydcway_domain/ydcway_domain.dart';

/// Platform capability report required of every adapter (TAD §3:
/// "platform capability reporting").
class EngineCapabilities {
  const EngineCapabilities({
    required this.engineName,
    this.engineVersion,
    this.supportedProtocols = const {},
    this.configFormat = 'none',
    this.configFormatVersion = 0,
    this.platform = 'unknown',
    this.license,
    this.notes = const {},
  });

  final String engineName;
  final String? engineVersion;

  /// Protocols this adapter can actually run on this platform.
  final Set<Protocol> supportedProtocols;

  /// E.g. 'mihomo-yaml' / 'share-link' and its format version.
  final String configFormat;
  final int configFormatVersion;

  /// 'android' | 'windows' | 'linux' | 'mock'
  final String platform;

  /// License identifier recorded in licenses/dependency_inventory.csv.
  final String? license;

  final Map<String, Object?> notes;

  bool supports(Protocol p) => supportedProtocols.contains(p);
}
