import 'enums.dart';
import 'exceptions.dart';
import 'ids.dart';
import 'json_utils.dart';
import 'schema.dart';

/// One risk assessment of a node (DATABASE 2.5).
///
/// Stored independently of availability scores; reasons are always
/// recorded so the UI can show *why* a level was assigned — no opaque
/// "safety score" (PRD 4.2 / 4.5).
class NodeRiskAssessment {
  NodeRiskAssessment({
    required this.id,
    required this.nodeId,
    required this.riskLevel,
    this.sourceScore,
    this.intelligenceHits,
    this.ipChangeFlag = false,
    this.configValid,
    this.reasons = const {},
    DateTime? assessedAt,
    Map<String, Object?>? unknownFields,
  })  : assessedAt = assessedAt ?? DateTime.now().toUtc(),
        unknownFields = Map.unmodifiable(unknownFields ?? const {});

  factory NodeRiskAssessment.evaluate(
    String nodeId, {
    required RiskLevel riskLevel,
    double? sourceScore,
    int? intelligenceHits,
    bool ipChangeFlag = false,
    bool? configValid,
    Map<String, Object?> reasons = const {},
    DateTime? assessedAt,
  }) {
    if (sourceScore != null && (sourceScore < 0 || sourceScore > 1)) {
      throw const DomainModelException('source_score', 'score must be in 0..1');
    }
    return NodeRiskAssessment(
      id: Ids.uuidv4(),
      nodeId: nodeId,
      riskLevel: riskLevel,
      sourceScore: sourceScore,
      intelligenceHits: intelligenceHits,
      ipChangeFlag: ipChangeFlag,
      configValid: configValid,
      reasons: reasons,
      assessedAt: assessedAt,
    );
  }

  final String id;
  final String nodeId;
  final RiskLevel riskLevel;
  /// 0..1 source-transparency score (null = not scored).
  final double? sourceScore;
  final int? intelligenceHits;
  final bool ipChangeFlag;
  final bool? configValid;

  /// Free-form, JSON-safe reasons, e.g. {ip_changed_cross_region: true}.
  final Map<String, Object?> reasons;
  final DateTime assessedAt;
  final Map<String, Object?> unknownFields;

  static const Set<String> _knownKeys = {
    Schema.key,
    'id', 'node_id', 'risk_level', 'source_score', 'intelligence_hits',
    'ip_change_flag', 'config_valid', 'reasons', 'assessed_at',
  };

  factory NodeRiskAssessment.fromJson(
    Map<String, dynamic> json, {
    String where = 'node_risk',
  }) {
    J.checkJsonSafe(json['reasons'], '$where.reasons');
    return NodeRiskAssessment(
      id: J.str(json, 'id', where: where),
      nodeId: J.str(json, 'node_id', where: where),
      riskLevel:
          RiskLevel.parse(J.str(json, 'risk_level', where: where), where: where),
      sourceScore: J.doubleOrNull(json, 'source_score', where: where),
      intelligenceHits: J.intOrNull(json, 'intelligence_hits', where: where),
      ipChangeFlag: J.boolOrNull(json, 'ip_change_flag', where: where) ?? false,
      configValid: J.boolOrNull(json, 'config_valid', where: where),
      reasons: J.objOrNull(json, 'reasons', where: where),
      assessedAt: J.dateOrNull(json, 'assessed_at', where: where),
      unknownFields: J.unknownFields(json, _knownKeys),
    );
  }

  Map<String, Object?> toJson() {
    final out = <String, Object?>{
      Schema.key: Schema.version,
      'id': id,
      'node_id': nodeId,
      'risk_level': riskLevel.name,
      'source_score': sourceScore,
      'intelligence_hits': intelligenceHits,
      'ip_change_flag': ipChangeFlag,
      'config_valid': configValid,
      'reasons': reasons.isEmpty ? null : reasons,
      'assessed_at': assessedAt.toIso8601String(),
    }..removeWhere((_, v) => v == null);
    out.addAll(unknownFields);
    return out;
  }
}
