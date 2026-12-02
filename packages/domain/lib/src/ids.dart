import 'dart:math';
import 'dart:typed_data';

/// Stable identifier helpers. No external dependency: UUIDv4 from
/// [Random.secure] (the only third-party-credential-free randomness we
/// use; keeps the license inventory small).
class Ids {
  Ids._();

  static final _rng = Random.secure();

  /// Generates a new random UUIDv4 string.
  static String uuidv4() {
    final bytes = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      bytes[i] = _rng.nextInt(256);
    }
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 1
    final h = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }
}
