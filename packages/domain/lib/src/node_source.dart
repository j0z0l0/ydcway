import 'enums.dart';
import 'ids.dart';
import 'json_utils.dart';
import 'schema.dart';

/// A node source (PRD 3.4 / DATABASE 2.2).
///
/// [sourceUri] holds the address or local identifier only. Subscription
/// credentials belong in the secure credential store and are referenced by
/// [credentialRef] — never inlined here (DATABASE 2.2 note).
class NodeSource {
  NodeSource({
    required this.id,
    required this.name,
    required this.sourceType,
    this.sourceUri,
    this.credentialRef,
    this.authorizationStatus = AuthorizationStatus.unknown,
    this.trustTier = SourceTier.t0,
    this.status = SourceStatus.unknown,
    this.lastSyncAt,
    DateTime? createdAt,
    Map<String, Object?>? unknownFields,
  })  : createdAt = createdAt ?? DateTime.now().toUtc(),
        unknownFields = Map.unmodifiable(unknownFields ?? const {});

  final String id;
  final String name;
  final SourceType sourceType;
  final String? sourceUri;
  final String? credentialRef;
  final AuthorizationStatus authorizationStatus;
  final SourceTier trustTier;
  final SourceStatus status;
  final DateTime? lastSyncAt;
  final DateTime createdAt;
  final Map<String, Object?> unknownFields;

  factory NodeSource.create({
    required String name,
    required SourceType sourceType,
    String? sourceUri,
    AuthorizationStatus authorizationStatus = AuthorizationStatus.pending,
    SourceTier trustTier = SourceTier.t2,
  }) {
    return NodeSource(
      id: Ids.uuidv4(),
      name: name,
      sourceType: sourceType,
      sourceUri: sourceUri,
      authorizationStatus: authorizationStatus,
      trustTier: trustTier,
      status: SourceStatus.active,
    );
  }

  static const Set<String> _knownKeys = {
    Schema.key,
    'id', 'name', 'source_type', 'source_uri', 'credential_ref',
    'authorization_status', 'trust_tier', 'status', 'last_sync_at',
    'created_at',
  };

  factory NodeSource.fromJson(Map<String, dynamic> json, {String where = 'node_source'}) {
    final tierRaw = J.intOrNull(json, 'trust_tier', where: where);
    return NodeSource(
      id: J.str(json, 'id', where: where),
      name: J.str(json, 'name', where: where),
      sourceType:
          SourceType.parse(J.str(json, 'source_type', where: where), where: where),
      sourceUri: J.strOrNull(json, 'source_uri', where: where),
      credentialRef: J.strOrNull(json, 'credential_ref', where: where),
      authorizationStatus: AuthorizationStatus.parse(
        J.str(json, 'authorization_status', where: where),
        where: where,
      ),
      trustTier:
          tierRaw == null ? SourceTier.t0 : SourceTier.parse(tierRaw, where: where),
      status: SourceStatus.parse(J.str(json, 'status', where: where), where: where),
      lastSyncAt: J.dateOrNull(json, 'last_sync_at', where: where),
      createdAt: J.dateOrNull(json, 'created_at', where: where),
      unknownFields: J.unknownFields(json, _knownKeys),
    );
  }

  Map<String, Object?> toJson() {
    final out = <String, Object?>{
      Schema.key: Schema.version,
      'id': id,
      'name': name,
      'source_type': sourceType.name,
      'source_uri': sourceUri,
      'credential_ref': credentialRef,
      'authorization_status': authorizationStatus.name,
      'trust_tier': trustTier.value,
      'status': status.name,
      'last_sync_at': lastSyncAt?.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
    }..removeWhere((_, v) => v == null);
    out.addAll(unknownFields);
    return out;
  }

  @override
  String toString() => 'NodeSource($id ${name.isEmpty ? '∅' : name} ${sourceType.name})';

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! NodeSource) return false;
    return id == other.id &&
        name == other.name &&
        sourceType == other.sourceType &&
        sourceUri == other.sourceUri &&
        credentialRef == other.credentialRef &&
        authorizationStatus == other.authorizationStatus &&
        trustTier == other.trustTier &&
        status == other.status &&
        lastSyncAt?.toUtc() == other.lastSyncAt?.toUtc() &&
        createdAt.toUtc() == other.createdAt.toUtc();
  }

  @override
  int get hashCode => Object.hashAll([
        id,
        name,
        sourceType,
        sourceUri,
        credentialRef,
        authorizationStatus,
        trustTier,
        status,
        lastSyncAt?.toUtc(),
        createdAt.toUtc(),
      ]);
}
