/// Controlled error for domain-model validation.
///
/// Invalid data must never silently corrupt a record: every parse path
/// either returns a well-defined value or throws [DomainModelException]
/// with the offending field path.
class DomainModelException implements Exception {
  const DomainModelException(this.field, this.reason);

  /// Dotted JSON path of the offending value, e.g. `nodes[3].server_port`.
  final String field;

  final String reason;

  @override
  String toString() => 'DomainModelException($field): $reason';
}
