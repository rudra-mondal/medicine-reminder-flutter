import '../time/date_key.dart';
import '../time/time_of_day_key.dart';

/// Strict input sanitization and bounds enforcement across forms, storage & backups.
abstract final class InputValidator {
  static const int maxNameLength = 80;
  static const int maxDosageLength = 40;
  static const int maxMealCustomLength = 40;
  static const int maxNotesLength = 300;
  static const int maxDoseTimesPerDay = 8;
  static const int minIntervalDays = 1;
  static const int maxIntervalDays = 365;
  static const int minSnoozeMinutes = 5;
  static const int maxSnoozeMinutes = 120;
  static const int minNagIntervalMinutes = 5;
  static const int maxNagIntervalMinutes = 120;
  static const int minNagRepeats = 0;
  static const int maxNagRepeats = 12;
  static const int maxBackupBytes = 10 * 1024 * 1024; // 10 MB uncompressed data.json cap
  static const int maxMedrCompressedBytes = 15 * 1024 * 1024; // 15 MB compressed .medr cap
  static const int maxMedrUncompressedTotalBytes = 25 * 1024 * 1024; // 25 MB zip-bomb cap
  static const int maxMedrManifestBytes = 256 * 1024; // 256 KB manifest cap
  static const int maxMedrEntries = 200; // manifest + data + up to 198 thumbnails

  static final RegExp _controlChars = RegExp(r'[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]');

  /// Strips unsafe control chars, trims ends, and optionally collapses line breaks.
  static String sanitizeText(
    String raw, {
    required int maxLength,
    bool allowNewlines = false,
  }) {
    var cleaned = raw.replaceAll(_controlChars, '');
    if (!allowNewlines) {
      cleaned = cleaned.replaceAll(RegExp(r'[\r\n\t]+'), ' ');
      cleaned = cleaned.replaceAll(RegExp(r' {2,}'), ' ');
    } else {
      cleaned = cleaned.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    }
    cleaned = cleaned.trim();
    if (cleaned.length > maxLength) {
      cleaned = cleaned.substring(0, maxLength).trimRight();
    }
    return cleaned;
  }

  /// Validates medicine name; returns user-readable error or `null`.
  static String? validateMedicineName(String? raw) {
    final clean = sanitizeText(raw ?? '', maxLength: maxNameLength + 1);
    if (clean.isEmpty) return 'Please enter a medicine name.';
    if (clean.length > maxNameLength) {
      return 'Medicine name must be $maxNameLength characters or fewer.';
    }
    return null;
  }

  static String? validateDosage(String? raw) {
    final clean = sanitizeText(raw ?? '', maxLength: maxDosageLength + 1);
    if (clean.length > maxDosageLength) {
      return 'Dosage must be $maxDosageLength characters or fewer.';
    }
    return null;
  }

  static String? validateNotes(String? raw) {
    final clean = sanitizeText(
      raw ?? '',
      maxLength: maxNotesLength + 1,
      allowNewlines: true,
    );
    if (clean.length > maxNotesLength) {
      return 'Notes must be $maxNotesLength characters or fewer.';
    }
    return null;
  }

  static String? validateIntervalDays(int days) {
    if (days < minIntervalDays || days > maxIntervalDays) {
      return 'Repeat interval must be between $minIntervalDays and $maxIntervalDays days.';
    }
    return null;
  }

  static String? validateWeekdaysMask(int mask) {
    if (mask <= 0 || mask > 127) {
      return 'Please pick at least one day of the week.';
    }
    return null;
  }

  static String? validateDateRange(DateKey start, DateKey? end) {
    if (end != null && end.isBefore(start)) {
      return 'End date cannot be before start date.';
    }
    return null;
  }

  static String? validateDoseTimes(List<TimeOfDayKey> times) {
    if (times.isEmpty) return 'Please add at least one dose time.';
    final unique = times.toSet();
    if (unique.length > maxDoseTimesPerDay) {
      return 'Maximum $maxDoseTimesPerDay dose times per day.';
    }
    return null;
  }

  static String? validateSnoozeMinutes(int minutes) {
    if (minutes < minSnoozeMinutes || minutes > maxSnoozeMinutes) {
      return 'Snooze must be between $minSnoozeMinutes and $maxSnoozeMinutes minutes.';
    }
    return null;
  }

  static String? validateNagInterval(int minutes) {
    if (minutes < minNagIntervalMinutes || minutes > maxNagIntervalMinutes) {
      return 'Follow-up interval must be between $minNagIntervalMinutes and $maxNagIntervalMinutes minutes.';
    }
    return null;
  }

  static String? validateNagRepeats(int repeats) {
    if (repeats < minNagRepeats || repeats > maxNagRepeats) {
      return 'Follow-up repeats must be between $minNagRepeats and $maxNagRepeats.';
    }
    return null;
  }

  /// Normalizes dose times: deduplicates and sorts chronologically.
  static List<TimeOfDayKey> normalizeDoseTimes(Iterable<TimeOfDayKey> times) {
    final sorted = times.toSet().toList()..sort();
    return sorted;
  }
}
