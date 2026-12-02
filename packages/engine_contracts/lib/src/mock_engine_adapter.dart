import 'package:ydcway_domain/ydcway_domain.dart';

import 'capabilities.dart';
import 'engine_adapter.dart';
import 'engine_result.dart';

/// Test double for [EngineAdapter] (NW-003 acceptance: "Mock engine can
/// simulate startup failure, timeout, disconnection, and recovery").
///
/// The mock enforces the same timeout semantics as real adapters: a
/// simulated startup slower than [start]'s [EngineAdapter.start] timeout
/// produces E3002.
class MockEngineAdapter implements EngineAdapter {
  MockEngineAdapter({
    EngineCapabilities? capabilities,
    Map<String, Object?> Function(Map<String, Object?> config)? configValidator,
  })  : _capabilities = capabilities ??
            const EngineCapabilities(
              engineName: 'mock',
              engineVersion: '0.0.0',
              supportedProtocols: {Protocol.vless, Protocol.wireguard},
              configFormat: 'mihomo-yaml',
              configFormatVersion: 1,
              platform: 'mock',
              license: 'MIT',
            ),
        _configValidator = configValidator;

  final EngineCapabilities _capabilities;

  /// Optional external validator; when null, built-in rules apply
  /// (missing node ref -> E2001; dangerous field `run_script` -> E2003).
  final Map<String, Object?> Function(Map<String, Object?> config)?
      _configValidator;

  // ---- observable state (test hooks) -------------------------------------
  EngineLifecycleState state = EngineLifecycleState.idle;
  DateTime? startedAt;
  int startCalls = 0;
  int stopCalls = 0;
  int disposeCalls = 0;
  bool isDisposed = false;
  final List<EngineLogEntry> logs = [];

  int _upload = 0;
  int _download = 0;

  // ---- scripted behaviors --------------------------------------------------
  EngineError? _nextStartFailure;
  Duration? _simulateStartupDelay;
  bool _simulateNextGetStatusDisconnect = false;
  Duration? _simulateStopHang;

  /// Script the next start() to fail with [error] (E3001 by default).
  void simulateStartupFailure({String code = EngineErrorCodes.startupFailed}) {
    _nextStartFailure = EngineError(
      code: code,
      message: 'scripted startup failure',
      retryable: code != EngineErrorCodes.processCrashed,
    );
  }

  /// Script the next start() to take [delay] before reporting; slower
  /// than the caller's timeout -> E3002.
  void simulateStartupDelay(Duration delay) => _simulateStartupDelay = delay;

  /// The next getStatus() reports the engine dropped out (E3006).
  void simulateDisconnect() => _simulateNextGetStatusDisconnect = true;

  /// After a simulated disconnect, move the engine back to running
  /// (recovery path).
  void recover() {
    state = EngineLifecycleState.running;
    startedAt = DateTime.now().toUtc();
    _log('info', 'engine recovered (mock)');
  }

  /// Simulate stop() taking [hang]; longer than the caller's timeout
  /// produces E3004.
  void simulateStopHang(Duration hang) => _simulateStopHang = hang;

  @override
  EngineCapabilities get capabilities => _capabilities;

  // ---- contract implementation --------------------------------------------
  @override
  Future<EngineResult<EngineCapabilities>> initialize() async {
    _requireLive();
    state = EngineLifecycleState.idle;
    _log('info', 'initialize (mock)');
    return EngineResult.ok(_capabilities);
  }

  @override
  Future<EngineResult<void>> validateConfig(Map<String, Object?> config) async {
    _requireLive();
    final external = _configValidator;
    if (external != null) {
      // The external validator signals validity by throwing a DomainModelException.
      try {
        external(config);
      } on DomainModelException catch (e) {
        return EngineResult.fail(
          EngineError(
            code: EngineErrorCodes.configInvalid,
            message: e.toString(),
          ),
        );
      }
      return EngineResult.okVoid();
    }
    // Built-in rules: node reference must exist; dangerous fields rejected.
    final ref = config['config_ref'] ?? config['node_ref'];
    if (ref is! String || ref.isEmpty) {
      return EngineResult.fail(
        const EngineError(
          code: EngineErrorCodes.configInvalid,
          message: 'missing node/config reference',
        ),
      );
    }
    final details = config['protocol_details'];
    if (details is Map && details.containsKey('run_script')) {
      return EngineResult.fail(
        const EngineError(
          code: EngineErrorCodes.configDangerousFields,
          message: 'config contains executable fields — rejected',
        ),
      );
    }
    return EngineResult.okVoid();
  }

  @override
  Future<EngineResult<void>> start(
    Map<String, Object?> config, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    _requireLive();
    if (state != EngineLifecycleState.idle &&
        state != EngineLifecycleState.stopped &&
        state != EngineLifecycleState.error) {
      return EngineResult.fail(
        EngineError(
          code: EngineErrorCodes.startupFailed,
          message: 'cannot start from ${state.name}',
        ),
      );
    }
    startCalls++;
    final validation = await validateConfig(config);
    if (!validation.success) return EngineResult.fail(validation.error!);

    state = EngineLifecycleState.starting;
    final delay = _simulateStartupDelay;
    if (delay != null) {
      await Future<void>.delayed(delay);
      _simulateStartupDelay = null;
      if (delay > timeout) {
        state = EngineLifecycleState.error;
        _log('error', 'startup timed out after $timeout (mock)');
        return EngineResult.fail(
          EngineError(
            code: EngineErrorCodes.startupTimeout,
            message: 'engine did not report ready within $timeout',
            retryable: true,
          ),
          elapsed: delay,
        );
      }
    }
    final failure = _nextStartFailure;
    if (failure != null) {
      _nextStartFailure = null;
      state = EngineLifecycleState.error;
      _log('error', 'startup failed: ${failure.code} (mock)');
      return EngineResult.fail(failure);
    }
    startedAt = DateTime.now().toUtc();
    state = EngineLifecycleState.running;
    _log('info', 'engine started (mock)');
    return EngineResult.okVoid();
  }

  @override
  Future<EngineResult<void>> stop({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    _requireLive();
    if (state != EngineLifecycleState.running) {
      return EngineResult.okVoid(); // stopping when not running is a no-op
    }
    stopCalls++;
    state = EngineLifecycleState.stopping;
    final hang = _simulateStopHang;
    if (hang != null) {
      _simulateStopHang = null;
      await Future<void>.delayed(hang);
      if (hang > timeout) {
        state = EngineLifecycleState.error;
        _log('error', 'stop timed out after $timeout (mock)');
        return EngineResult.fail(
          EngineError(
            code: EngineErrorCodes.stopTimeout,
            message: 'engine did not stop within $timeout',
            retryable: true,
          ),
          elapsed: hang,
        );
      }
    }
    state = EngineLifecycleState.stopped;
    startedAt = null;
    _log('info', 'engine stopped (mock)');
    return EngineResult.okVoid();
  }

  @override
  Future<EngineResult<EngineStatus>> switchNode(
    Map<String, Object?> config, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    _requireLive();
    if (state != EngineLifecycleState.running) {
      return EngineResult.fail(
        const EngineError(
          code: EngineErrorCodes.switchFailed,
          message: 'switchNode requires a running engine',
        ),
      );
    }
    state = EngineLifecycleState.starting; // hot-switch blip
    state = EngineLifecycleState.running;
    _log('info', 'switched node (mock)');
    return EngineResult.ok(_status());
  }

  @override
  Future<EngineResult<EngineStatus>> getStatus() async {
    _requireLive();
    if (_simulateNextGetStatusDisconnect) {
      _simulateNextGetStatusDisconnect = false;
      state = EngineLifecycleState.error;
      _log('error', 'engine disconnected (mock)');
      return EngineResult.ok(
        _status(lastError: EngineErrorCodes.disconnected),
      );
    }
    return EngineResult.ok(_status());
  }

  @override
  Future<EngineResult<TrafficStats>> getTrafficStats() async {
    _requireLive();
    if (state != EngineLifecycleState.running) {
      return EngineResult.fail(
        const EngineError(
          code: EngineErrorCodes.startupFailed,
          message: 'traffic stats only available while running',
        ),
      );
    }
    _upload += 1024; // mock counters move so tests can observe monotonicity
    _download += 2048;
    return EngineResult.ok(
      TrafficStats(
        uploadBytes: _upload,
        downloadBytes: _download,
        sampledAt: DateTime.now().toUtc(),
      ),
    );
  }

  @override
  Future<EngineResult<List<EngineLogEntry>>> getLogs({int limit = 200}) async {
    _requireLive();
    final from = logs.length - limit;
    return EngineResult.ok(
      from < 0 ? List.of(logs) : List.generate(
          logs.length - from, (i) => logs[from + i], growable: false),
    );
  }

  @override
  Future<EngineResult<void>> dispose() async {
    disposeCalls++;
    isDisposed = true;
    if (state == EngineLifecycleState.running ||
        state == EngineLifecycleState.starting) {
      _log('warn', 'dispose while engine was ${state.name} — quiescing');
    }
    state = EngineLifecycleState.idle;
    startedAt = null;
    _log('info', 'disposed (mock)');
    return EngineResult.okVoid();
  }

  // ---- helpers ------------------------------------------------------------
  void _requireLive() {
    if (isDisposed) {
      throw StateError('MockEngineAdapter disposed — contract violation');
    }
  }

  void _log(String level, String message) {
    logs.add(EngineLogEntry(
      timestamp: DateTime.now().toUtc(),
      level: level,
      message: message,
    ));
  }

  EngineStatus _status({String? lastError}) {
    return EngineStatus(
      state: state,
      observedAt: DateTime.now().toUtc(),
      engineName: _capabilities.engineName,
      engineVersion: _capabilities.engineVersion,
      startedAt: startedAt,
      lastError: lastError,
    );
  }
}
