import 'dart:async';

import 'package:ydcway_domain/ydcway_domain.dart';

/// Unified result wrapper for every EngineAdapter call (NW-003).
///
/// Adapters must never throw across the contract boundary for expected
/// failures: expected failures come back as [fail]. Uncaught platform
/// exceptions are a contract violation (bug), and tests assert that too.
class EngineResult<T> {
  const EngineResult._({
    required this.success,
    this.value,
    this.error,
    this.elapsed,
  });

  factory EngineResult.ok(T value, {Duration? elapsed}) {
    return EngineResult<T>._(
      success: true,
      value: value,
      elapsed: elapsed,
    );
  }

  static EngineResult<void> okVoid({Duration? elapsed}) {
    return EngineResult<void>._(success: true, elapsed: elapsed);
  }

  factory EngineResult.fail(EngineError error, {Duration? elapsed}) {
    return EngineResult<T>._(success: false, error: error, elapsed: elapsed);
  }

  final bool success;
  final T? value;
  final EngineError? error;
  final Duration? elapsed;

  /// Propagates failure or maps the value.
  R map<R>(R Function(T value) f) {
    if (!success) {
      return throw StateError('map() on failed EngineResult');
    }
    return f(value as T);
  }

  /// Flat-map over the result; [f] may return synchronously.
  Future<EngineResult<R>> andThen<R>(
    FutureOr<EngineResult<R>> Function(T value) f,
  ) async {
    if (!success) {
      return EngineResult<R>.fail(error!);
    }
    return f(value as T);
  }

  @override
  String toString() => success ? 'ok(${value == null ? 'void' : value})'
      : 'fail(${error!.code})';
}

/// A one-line engine log entry surfaced by getLogs().
///
/// Messages must never contain credentials or traffic content
/// (AGENTS §4); adapters are responsible for redaction.
class EngineLogEntry {
  const EngineLogEntry({
    required this.timestamp,
    required this.level,
    required this.message,
  });

  final DateTime timestamp;
  /// info | warn | error
  final String level;
  final String message;
}
