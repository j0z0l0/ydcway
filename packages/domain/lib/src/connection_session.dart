import 'enums.dart';
import 'exceptions.dart';
import 'ids.dart';
import 'json_utils.dart';
import 'schema.dart';

/// One connection session record (PRD 3.6 / DATABASE 2.6).
///
/// Local-first by design: no browsing content, no per-site logs — only
/// what the product itself did (started/stopped which node, for how
/// long, with what exit IP).
class ConnectionSession {
  ConnectionSession({
    required this.id,
    required this.nodeId,
    required this.startedAt,
    this.endedAt,
    this.exitIpSnapshot,
    this.status = ConnectionStatus.active,
    this.failureCode,
    Map<String, Object?>? unknownFields,
  }) : unknownFields = Map.unmodifiable(unknownFields ?? const {});

  factory ConnectionSession.begin(String nodeId, {DateTime? startedAt}) {
    return ConnectionSession(
      id: Ids.uuidv4(),
      nodeId: nodeId,
      startedAt: startedAt ?? DateTime.now().toUtc(),
    );
  }

  final String id;
  final String nodeId;
  final DateTime startedAt;
  final DateTime? endedAt;
  final String? exitIpSnapshot;
  final ConnectionStatus status;
  final String? failureCode;
  final Map<String, Object?> unknownFields;

  int get durationSeconds {
    final end = endedAt;
    if (end == null) return 0;
    return end.difference(startedAt).inSeconds;
  }

  ConnectionSession closed({
    required DateTime endedAt,
    required ConnectionStatus status,
    String? exitIpSnapshot,
    String? failureCode,
  }) {
    return ConnectionSession(
      id: id,
      nodeId: nodeId,
      startedAt: startedAt,
      endedAt: endedAt,
      exitIpSnapshot: exitIpSnapshot ?? this.exitIpSnapshot,
      status: status,
      failureCode: failureCode ?? this.failureCode,
    );
  }

  static const Set<String> _knownKeys = {
    Schema.key,
    'session_id', 'node_id', 'started_at', 'ended_at', 'exit_ip_snapshot',
    'connection_status', 'duration_seconds', 'failure_code',
  };

  factory ConnectionSession.fromJson(
    Map<String, dynamic> json, {
    String where = 'session',
  }) {
    // Accept both `id` (internal) and `session_id` (DATABASE 2.6 naming).
    final id = json['session_id'] ?? json['id'];
    if (id is! String || id.isEmpty) {
      throw DomainModelException('$where.session_id', 'missing or empty session id');
    }
    return ConnectionSession(
      id: id,
      nodeId: J.str(json, 'node_id', where: where),
      startedAt: J.dateOrNull(json, 'started_at', where: where) ??
          DateTime.now().toUtc(),
      endedAt: J.dateOrNull(json, 'ended_at', where: where),
      exitIpSnapshot: J.strOrNull(json, 'exit_ip_snapshot', where: where),
      status: ConnectionStatus.parse(
        J.str(json, 'connection_status', where: where),
        where: where,
      ),
      failureCode: J.strOrNull(json, 'failure_code', where: where),
      unknownFields: J.unknownFields(json, _knownKeys),
    );
  }

  Map<String, Object?> toJson() {
    final out = <String, Object?>{
      Schema.key: Schema.version,
      'session_id': id,
      'node_id': nodeId,
      'started_at': startedAt.toIso8601String(),
      'ended_at': endedAt?.toIso8601String(),
      'exit_ip_snapshot': exitIpSnapshot,
      'connection_status': status.name,
      'duration_seconds': endedAt == null ? null : durationSeconds,
      'failure_code': failureCode,
    }..removeWhere((_, v) => v == null);
    out.addAll(unknownFields);
    return out;
  }
}
