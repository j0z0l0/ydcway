import 'json_utils.dart';
import 'schema.dart';

/// Unified engine error codes (NW-003 / TAD 3 "错误码映射").
///
/// Format: `E<area><seq>` — stable strings; UI and adapters must key on
/// [code], never on the human message.
class EngineErrorCodes {
  EngineErrorCodes._();

  // E1 — engine binary / installation
  static const String engineNotInstalled = 'E1001';
  static const String binaryChecksumMismatch = 'E1002';
  static const String licenseMissing = 'E1003';

  // E2 — configuration
  static const String configInvalid = 'E2001';
  static const String configUnsupportedProtocol = 'E2002';
  static const String configDangerousFields = 'E2003';
  static const String configCredentialMissing = 'E2004';

  // E3 — lifecycle
  static const String startupFailed = 'E3001';
  static const String startupTimeout = 'E3002';
  static const String processCrashed = 'E3003';
  static const String stopTimeout = 'E3004';
  static const String switchFailed = 'E3005';
  static const String disconnected = 'E3006';

  // E4 — platform / permissions
  static const String vpnAuthorizationDenied = 'E4001';
  static const String vpnRevoked = 'E4002';
  static const String driverMissing = 'E4003';
  static const String adminRequired = 'E4004';
  static const String tunCreationFailed = 'E4005';

  // E5 — resource cleanup
  static const String dnsRouteRestoreFailed = 'E5001';
  static const String resourceLeak = 'E5002';
}

/// A controlled engine error (NW-002 / NW-003).
class EngineError {
  const EngineError({
    required this.code,
    required this.message,
    this.cause,
    this.retryable = false,
    this.platform = const {},
  });

  /// One of [EngineErrorCodes] (or a documented future code).
  final String code;

  /// Human-readable detail. May be localized; never the source of truth.
  final String message;

  /// Original exception string, if any. No credentials.
  final String? cause;

  /// Whether the caller may retry the same operation.
  final bool retryable;

  /// Adapter-specific, JSON-safe context (interface names, exit codes).
  final Map<String, Object?> platform;

  Map<String, Object?> toJson() {
    J.checkJsonSafe(platform);
    final out = <String, Object?>{
      Schema.key: Schema.version,
      'code': code,
      'message': message,
      'cause': cause,
      'retryable': retryable,
      'platform': platform.isEmpty ? null : platform,
    }..removeWhere((_, v) => v == null);
    return out;
  }

  factory EngineError.fromJson(Map<String, dynamic> json, {String where = 'engine_error'}) {
    J.checkJsonSafe(json['platform'], '$where.platform');
    return EngineError(
      code: J.str(json, 'code', where: where),
      message: J.str(json, 'message', where: where),
      cause: J.strOrNull(json, 'cause', where: where),
      retryable: J.boolOrNull(json, 'retryable', where: where) ?? false,
      platform: J.objOrNull(json, 'platform', where: where),
    );
  }

  @override
  String toString() => 'EngineError($code: $message)';
}
