import 'exceptions.dart';
import 'ids.dart';
import 'json_utils.dart';
import 'schema.dart';

/// One availability measurement of a node (DATABASE 2.4).
///
/// Availability data is deliberately kept separate from risk data —
/// "reachable now" is never "safe" (PRD 4.2).
class NodeHealth {
  NodeHealth({
    required this.id,
    required this.nodeId,
    required this.reachable,
    this.latencyMs,
    this.packetLoss,
    this.testRegion,
    this.errorCode,
    DateTime? testedAt,
    Map<String, Object?>? unknownFields,
  })  : testedAt = testedAt ?? DateTime.now().toUtc(),
        unknownFields = Map.unmodifiable(unknownFields ?? const {});

  factory NodeHealth.record(
    String nodeId, {
    required bool reachable,
    int? latencyMs,
    double? packetLoss,
    String? testRegion,
    String? errorCode,
    DateTime? testedAt,
  }) {
    if (latencyMs != null && latencyMs < 0) {
      throw const DomainModelException('latency_ms', 'negative latency');
    }
    if (packetLoss != null && (packetLoss < 0 || packetLoss > 100)) {
      throw const DomainModelException('packet_loss', 'loss must be in 0..100');
    }
    return NodeHealth(
      id: Ids.uuidv4(),
      nodeId: nodeId,
      reachable: reachable,
      latencyMs: latencyMs,
      packetLoss: packetLoss,
      testRegion: testRegion,
      errorCode: errorCode,
      testedAt: testedAt,
    );
  }

  final String id;
  final String nodeId;
  final bool reachable;
  final int? latencyMs;
  /// Percent 0..100.
  final double? packetLoss;
  final String? testRegion;
  final String? errorCode;
  final DateTime testedAt;
  final Map<String, Object?> unknownFields;

  static const Set<String> _knownKeys = {
    Schema.key,
    'id', 'node_id', 'reachable', 'latency_ms', 'packet_loss',
    'test_region', 'error_code', 'tested_at',
  };

  factory NodeHealth.fromJson(Map<String, dynamic> json, {String where = 'node_health'}) {
    return NodeHealth(
      id: J.str(json, 'id', where: where),
      nodeId: J.str(json, 'node_id', where: where),
      reachable: J.boolOrNull(json, 'reachable', where: where) ?? false,
      latencyMs: J.intOrNull(json, 'latency_ms', where: where),
      packetLoss: J.doubleOrNull(json, 'packet_loss', where: where),
      testRegion: J.strOrNull(json, 'test_region', where: where),
      errorCode: J.strOrNull(json, 'error_code', where: where),
      testedAt: J.dateOrNull(json, 'tested_at', where: where),
      unknownFields: J.unknownFields(json, _knownKeys),
    );
  }

  Map<String, Object?> toJson() {
    final out = <String, Object?>{
      Schema.key: Schema.version,
      'id': id,
      'node_id': nodeId,
      'reachable': reachable,
      'latency_ms': latencyMs,
      'packet_loss': packetLoss,
      'test_region': testRegion,
      'error_code': errorCode,
      'tested_at': testedAt.toIso8601String(),
    }..removeWhere((_, v) => v == null);
    out.addAll(unknownFields);
    return out;
  }
}
