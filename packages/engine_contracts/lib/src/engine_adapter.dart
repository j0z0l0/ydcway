import 'package:ydcway_domain/ydcway_domain.dart';

import 'capabilities.dart';
import 'engine_result.dart';

/// Unified traffic counters returned by getTrafficStats().
class TrafficStats {
  const TrafficStats({
    required this.uploadBytes,
    required this.downloadBytes,
    required this.sampledAt,
    this.activeConnections,
  });

  final int uploadBytes;
  final int downloadBytes;
  final int? activeConnections;
  final DateTime sampledAt;
}

/// The engine boundary (TAD §3, NW-003).
///
/// Contract rules:
///  * UI/domain code may ONLY talk to engines through this interface.
///  * [config] maps are the normalized engine config produced by the
///    configuration package — never raw user input, never secrets:
///    credential material is referenced, resolved inside the adapter's
///    secure store.
///  * Timeout behavior: every start/stop/switchNode takes a [timeout].
///    The adapter itself enforces it (races the underlying process
///    against the deadline) and returns E3002/E3004 instead of hanging.
///  * Cancellation: adapters may expose cancellation via [dispose];
///    in-flight operations must finish with a failure result, never leak
///    handles.
///  * Cancellation behavior between start() and dispose(): a dispose()
///    while starting/stopping must quiesce the engine (stop the process,
///    release interfaces) and only return after resources are released.
///  * Crash recovery: after processCrashed (E3003), the adapter returns
///    to [EngineLifecycleState.error]; the caller may recover by calling
///    start() again, which must re-establish from scratch.
abstract class EngineAdapter {
  /// Prepares the adapter (locates binaries, loads secure-store handles).
  /// Must be idempotent: calling it twice is harmless.
  Future<EngineResult<EngineCapabilities>> initialize();

  /// Validates an engine config before activation (SECURITY.md §3).
  /// Never mutates state.
  Future<EngineResult<void>> validateConfig(Map<String, Object?> config);

  /// Starts the engine with [config]. Enforces [timeout] (default 10s)
  /// and returns E3001/E3002 on failure.
  Future<EngineResult<void>> start(
    Map<String, Object?> config, {
    Duration timeout = const Duration(seconds: 10),
  });

  /// Stops the engine and releases platform resources (TUN/VPN
  /// interface, child process, file handles). Enforces [timeout]
  /// (E3004).
  Future<EngineResult<void>> stop({
    Duration timeout = const Duration(seconds: 10),
  });

  /// Switches to a new node while connected where the engine supports
  /// hot-switch; otherwise stop+start under the hood. Fails with E3005
  /// when not currently running.
  Future<EngineResult<EngineStatus>> switchNode(
    Map<String, Object?> config, {
    Duration timeout = const Duration(seconds: 10),
  });

  /// Current lifecycle snapshot.
  Future<EngineResult<EngineStatus>> getStatus();

  /// Traffic counters since last start().
  Future<EngineResult<TrafficStats>> getTrafficStats();

  /// Last [limit] redacted log lines.
  Future<EngineResult<List<EngineLogEntry>>> getLogs({int limit = 200});

  /// Releases everything and makes the adapter unusable.
  Future<EngineResult<void>> dispose();

  /// Read-only capability view before initialize() where available.
  EngineCapabilities get capabilities;
}
