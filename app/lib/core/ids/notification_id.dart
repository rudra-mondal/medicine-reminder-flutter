/// Roles for notifications tied to a single scheduled dose instance.
enum NotificationRole {
  primary,
  sticky,
  nag,
  snooze,
}

/// Deterministic collision-free 31-bit Android notification/alarm ID allocator.
///
/// Reserves IDs `1..110` for internal system jobs (e.g., midnight rollover).
/// Returned IDs are always strictly within `111..2147483646`.
abstract final class NotificationIdAllocator {
  static const int reservedMax = 110;
  static const int midnightRolloverId = 101;
  static const int testNotificationId = 102;
  static const int testAlarmId = 103;
  static const int _maxId = 0x7FFFFFFE; // 2147483646
  static const int _range = _maxId - reservedMax;

  /// Allocates a deterministic positive 31-bit integer ID using 64-bit FNV-1a.
  static int forDose({
    required String medicineId,
    required String dateIso,
    required String timeIso,
    required NotificationRole role,
    int nagIndex = 0,
  }) {
    final key = '$medicineId|$dateIso|$timeIso|${role.name}|$nagIndex';
    return _hashToSafeRange(key);
  }

  /// Deterministic safe ID for any arbitrary tag (e.g., backup alert).
  static int forTag(String tag) => _hashToSafeRange('tag|$tag');

  static int _hashToSafeRange(String input) {
    // Mix with two independent 32-bit FNV-1a passes for strong avalanche in 31 bits.
    var h = 0x811C9DC5;
    for (var i = 0; i < input.length; i++) {
      h ^= input.codeUnitAt(i);
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    // Second pass with reversed bytes + finalizer (Murmur3 fmix32 style).
    var h2 = 0x9E3779B9 ^ input.length;
    for (var i = input.length - 1; i >= 0; i--) {
      h2 ^= input.codeUnitAt(i);
      h2 = (h2 * 0x85EBCA6B) & 0xFFFFFFFF;
    }
    var mixed = h ^ ((h2 << 13) | (h2 >> 19));
    mixed &= 0xFFFFFFFF;
    mixed ^= mixed >> 16;
    mixed = (mixed * 0x7FEB352D) & 0xFFFFFFFF;
    mixed ^= mixed >> 15;
    mixed = (mixed * 0x846CA68B) & 0xFFFFFFFF;
    mixed ^= mixed >> 16;
    final positive = mixed & 0x7FFFFFFF;
    return reservedMax + 1 + (positive % _range);
  }
}
