/// Domain schema versioning.
///
/// Every serialized ydcway record carries [version] so that importers and
/// backup/restore can detect format drift without guessing.
class Schema {
  Schema._();

  /// Bump when a model gains/changes field semantics (not for additive-only
  /// optional fields, which must be tolerated by readers).
  static const int version = 1;

  /// JSON key used to carry the version.
  static const String key = 'schema_version';
}
