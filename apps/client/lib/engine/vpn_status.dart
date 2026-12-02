/// 引擎状态。桌面与安卓共用一套字段，平台差异由各引擎自己填。
class VpnStatus {
  const VpnStatus({
    required this.state,
    required this.fd,
    required this.error,
    required this.connectedSeconds,
    required this.engineState,
    required this.engineError,
    required this.engineVersion,
    required this.establishCount,
  });

  final String state; // idle / starting / running / stopped / error
  final int? fd;
  final String? error;
  final int connectedSeconds;
  final String engineState;
  final String? engineError;
  final String? engineVersion;
  final int establishCount;

  // The native side reports "established" once the tunnel is up (it never uses
  // "running" for the tunnel itself), so both spellings must count; otherwise
  // the UI shows 未连接 while traffic is already flowing.
  bool get isRunning =>
      (state == 'running' || state == 'established') && engineState == 'running';
  bool get isBusy =>
      state == 'starting' || state == 'establishing' || engineState == 'starting';

  static const idle = VpnStatus(
    state: 'idle',
    fd: null,
    error: null,
    connectedSeconds: 0,
    engineState: 'stopped',
    engineError: null,
    engineVersion: null,
    establishCount: 0,
  );

  factory VpnStatus.fromMap(Map<dynamic, dynamic> map) => VpnStatus(
    state: (map['state'] as String?) ?? 'idle',
    fd: (map['fd'] as num?)?.toInt(),
    error: map['error'] as String?,
    connectedSeconds: (map['connectedSeconds'] as num?)?.toInt() ?? 0,
    engineState: (map['engineState'] as String?) ?? 'stopped',
    engineError: map['engineError'] as String?,
    engineVersion: map['engineVersion'] as String?,
    establishCount: (map['establishCount'] as num?)?.toInt() ?? 0,
  );
}
