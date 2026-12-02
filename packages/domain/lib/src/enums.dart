import 'exceptions.dart';

/// Node source trust tiers (PRD 4.1 / DATABASE 2.1).
///
/// T0 = unknown source or failed validation — must never auto-enable.
enum SourceTier {
  t0(0), t1(1), t2(2), t3(3);

  const SourceTier(this.value);

  final int value;

  static SourceTier parse(int v, {required String where}) {
    for (final t in values) {
      if (t.value == v) return t;
    }
    throw DomainModelException('$where.source_tier', 'value $v not in T0..T3');
  }
}

/// Node protocol. Unknown protocols are preserved as [unknown] (never an
/// error) so a stale import cannot corrupt the record; the node simply
/// cannot be activated until re-validated.
enum Protocol {
  vless,
  wireguard,
  trojan,
  shadowsocks,
  hysteria,
  tuic,
  snell,
  unknown;

  static Protocol parse(String s, {required String where}) {
    for (final p in values) {
      if (p.name == s) return p;
    }
    return unknown; // controlled unknown, documented
  }
}

/// IP network type classification. Missing intelligence stays [unknown];
/// it is never defaulted to "safe". Enum names are the JSON tokens.
enum IpType {
  datacenter,
  residential,
  mobile,
  unknown;

  static IpType parse(String s, {required String where}) {
    for (final p in values) {
      if (p.name == s) return p;
    }
    return unknown;
  }
}

enum SourceType {
  own,
  authorizedSubscription,
  public;

  static SourceType parse(String s, {required String where}) {
    for (final p in values) {
      if (p.name == s) return p;
    }
    throw DomainModelException(
      '$where.source_type',
      'unknown source type "$s" — controlled error, record rejected',
    );
  }
}

enum AuthorizationStatus {
  authorized,
  pending,
  revoked,
  expired,
  unknown;

  static AuthorizationStatus parse(String s, {required String where}) {
    for (final p in values) {
      if (p.name == s) return p;
    }
    return unknown;
  }
}

enum SourceStatus {
  active,
  paused,
  expired,
  unknown;

  static SourceStatus parse(String s, {required String where}) {
    for (final p in values) {
      if (p.name == s) return p;
    }
    return unknown;
  }
}

/// Risk levels (PRD 4.4). [unknown] is a first-class state: absence of
/// intelligence is NOT "safe".
enum RiskLevel {
  normal,
  observe,
  high,
  unknown;

  static RiskLevel parse(String s, {required String where}) {
    for (final p in values) {
      if (p.name == s) return p;
    }
    return unknown;
  }
}

enum ConnectionStatus {
  active,
  success,
  failure,
  error,
  unknown;

  static ConnectionStatus parse(String s, {required String where}) {
    for (final p in values) {
      if (p.name == s) return p;
    }
    return unknown;
  }
}

/// Engine lifecycle states (NW-003). Platform-neutral.
enum EngineLifecycleState {
  idle,
  starting,
  running,
  stopping,
  stopped,
  error;

  static EngineLifecycleState parse(String s, {String where = 'engine_state'}) {
    for (final p in values) {
      if (p.name == s) return p;
    }
    throw DomainModelException(
      where,
      'unknown engine lifecycle state "$s"',
    );
  }

  /// Legal transitions; used by MockEngineAdapter tests and by
  /// future adapters' sanity checks.
  static const Set<Set<EngineLifecycleState>> _legal = {
    {idle, starting},
    {starting, running, stopping, error},
    {running, stopping, error},
    {stopping, stopped, error},
    {error, idle},
    {stopped, idle},
  };

  static bool canTransition(EngineLifecycleState from, EngineLifecycleState to) {
    for (final s in _legal) {
      if (s.contains(from) && s.contains(to)) return true;
    }
    return from == to;
  }
}
