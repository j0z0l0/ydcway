import 'enums.dart';
import 'json_utils.dart';
import 'schema.dart';

/// Snapshot of an engine's lifecycle state (NW-003, TAD 2.2).
///
/// Platform-neutral: a PID or driver handle never appears here — platform
/// details stay in the adapter layer.
class EngineStatus {
  EngineStatus({
    required this.state,
    required this.observedAt,
    this.engineName,
    this.engineVersion,
    this.startedAt,
    this.lastError,
    Map<String, Object?>? platformDetails,
  }) : platformDetails = Map.unmodifiable(platformDetails ?? const {});

  final EngineLifecycleState state;
  final DateTime observedAt;
  final String? engineName;
  final String? engineVersion;
  final DateTime? startedAt;
  final String? lastError;

  /// Adapter-specific, JSON-safe extras (e.g. vpn interface name on
  /// Android, tun device on Windows). Never credentials.
  final Map<String, Object?> platformDetails;

  factory EngineStatus.fromJson(Map<String, dynamic> json, {String where = 'engine_status'}) {
    J.checkJsonSafe(json['platform_details'], '$where.platform_details');
    return EngineStatus(
      state: EngineLifecycleState.parse(J.str(json, 'state', where: where), where: where),
      observedAt: J.dateOrNull(json, 'observed_at', where: where) ??
          DateTime.now().toUtc(),
      engineName: J.strOrNull(json, 'engine_name', where: where),
      engineVersion: J.strOrNull(json, 'engine_version', where: where),
      startedAt: J.dateOrNull(json, 'started_at', where: where),
      lastError: J.strOrNull(json, 'last_error', where: where),
      platformDetails: J.objOrNull(json, 'platform_details', where: where),
    );
  }

  Map<String, Object?> toJson() {
    final out = <String, Object?>{
      Schema.key: Schema.version,
      'state': state.name,
      'observed_at': observedAt.toIso8601String(),
      'engine_name': engineName,
      'engine_version': engineVersion,
      'started_at': startedAt?.toIso8601String(),
      'last_error': lastError,
      'platform_details': platformDetails.isEmpty ? null : platformDetails,
    }..removeWhere((_, v) => v == null);
    return out;
  }
}
