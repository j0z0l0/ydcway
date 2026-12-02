import 'exceptions.dart';

/// Strict JSON field extraction. Every accessor throws a
/// [DomainModelException] with the dotted path on malformed input
/// instead of failing at an opaque `cast` site.
class J {
  J._();

  static String str(Map<String, dynamic> m, String key, {String where = '.'}) {
    final v = m[key];
    if (v == null) return '';
    if (v is! String) {
      throw DomainModelException('$where.$key', 'expected string, got ${v.runtimeType}');
    }
    return v;
  }

  static String? strOrNull(Map<String, dynamic> m, String key, {String where = '.'}) {
    final v = m[key];
    if (v == null) return null;
    if (v is! String) {
      throw DomainModelException('$where.$key', 'expected string or null, got ${v.runtimeType}');
    }
    return v;
  }

  static int? intOrNull(Map<String, dynamic> m, String key, {String where = '.'}) {
    final v = m[key];
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) {
      final i = v.toInt();
      if (i == v) return i;
    }
    throw DomainModelException('$where.$key', 'expected int, got $v');
  }

  static bool? boolOrNull(Map<String, dynamic> m, String key, {String where = '.'}) {
    final v = m[key];
    if (v == null) return null;
    if (v is! bool) {
      throw DomainModelException('$where.$key', 'expected bool, got $v');
    }
    return v;
  }

  static double? doubleOrNull(Map<String, dynamic> m, String key, {String where = '.'}) {
    final v = m[key];
    if (v == null) return null;
    if (v is num) return v.toDouble();
    throw DomainModelException('$where.$key', 'expected number, got $v');
  }

  /// ISO-8601 (UTC `Z`) datetimes; null when absent.
  static DateTime? dateOrNull(Map<String, dynamic> m, String key, {String where = '.'}) {
    final v = m[key];
    if (v == null) return null;
    if (v is! String) {
      throw DomainModelException('$where.$key', 'expected ISO-8601 string, got $v');
    }
    final parsed = DateTime.tryParse(v);
    if (parsed == null) {
      throw DomainModelException('$where.$key', 'unparseable date "$v"');
    }
    return parsed.toUtc();
  }

  /// JSON-safe extension slot (values must be String/int/bool/null/List/Map).
  static Map<String, Object?> objOrNull(
    Map<String, dynamic> m,
    String key, {
    String where = '.',
  }) {
    final v = m[key];
    if (v == null) return {};
    if (v is! Map) {
      throw DomainModelException('$where.$key', 'expected object, got ${v.runtimeType}');
    }
    return Map<String, Object?>.from(v);
  }

  /// Collects keys not present in [known] — unknown fields are retained,
  /// never dropped, so later schema versions keep the data (acceptance:
  /// "unknown fields do not silently corrupt existing records").
  static Map<String, Object?> unknownFields(
    Map<String, dynamic> m,
    Set<String> known,
  ) {
    final out = <String, Object?>{};
    for (final e in m.entries) {
      if (!known.contains(e.key)) out[e.key] = e.value;
    }
    return out;
  }

  /// Throws when [v] is not representable as JSON (extension slots must be
  /// JSON-safe so records survive encode/decode round-trips).
  static void checkJsonSafe(Object? v, [String path = 'value']) {
    if (v == null || v is String || v is int || v is double || v is bool) return;
    if (v is Map) {
      v.forEach((k, val) {
        if (k is! String) {
          throw DomainModelException(path, 'map key of type ${k.runtimeType} is not string');
        }
        checkJsonSafe(val, '$path.$k');
      });
      return;
    }
    if (v is List) {
      for (var i = 0; i < v.length; i++) {
        checkJsonSafe(v[i], '$path[$i]');
      }
      return;
    }
    throw DomainModelException(path, 'non-JSON-safe type ${v.runtimeType}');
  }
}

/// Deep equality over JSON-safe values (String/int/double/bool/null/List/Map),
/// used by domain model `==` without pulling in an extra package.
bool jsonDeepEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (!b.containsKey(e.key)) return false;
      if (!jsonDeepEquals(e.value, b[e.key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!jsonDeepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is num && b is num) return a.toDouble() == b.toDouble();
  return a == b;
}
