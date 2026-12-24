/// Immutable wall-clock time-of-day (`HH:mm`, minute precision 0..1439).
class TimeOfDayKey implements Comparable<TimeOfDayKey> {
  const TimeOfDayKey._(this.hour, this.minute);

  final int hour;
  final int minute;

  static final RegExp _strictPattern = RegExp(r'^\d{2}:\d{2}$');

  factory TimeOfDayKey(int hour, int minute) {
    if (hour < 0 || hour > 23) {
      throw FormatException('Invalid hour (0..23): $hour');
    }
    if (minute < 0 || minute > 59) {
      throw FormatException('Invalid minute (0..59): $minute');
    }
    return TimeOfDayKey._(hour, minute);
  }

  factory TimeOfDayKey.fromMinutesOfDay(int minutes) {
    if (minutes < 0 || minutes > 1439) {
      throw FormatException('Minutes of day out of range (0..1439): $minutes');
    }
    return TimeOfDayKey._(minutes ~/ 60, minutes % 60);
  }

  factory TimeOfDayKey.fromDateTime(DateTime dt) => TimeOfDayKey(dt.hour, dt.minute);

  static TimeOfDayKey? tryParse(String? raw) {
    if (raw == null || !_strictPattern.hasMatch(raw)) return null;
    final h = int.tryParse(raw.substring(0, 2));
    final m = int.tryParse(raw.substring(3, 5));
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return TimeOfDayKey._(h, m);
  }

  factory TimeOfDayKey.parse(String raw) {
    final parsed = tryParse(raw);
    if (parsed == null) {
      throw FormatException('Invalid TimeOfDayKey format: "$raw"');
    }
    return parsed;
  }

  int get minutesOfDay => hour * 60 + minute;

  String get iso =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  /// Friendly 12-hour label, e.g., `8:00 AM`, `12:30 PM`.
  String format12h() {
    final period = hour < 12 ? 'AM' : 'PM';
    final displayHour = hour == 0 ? 12 : (hour > 12 ? hour - 12 : hour);
    final mm = minute.toString().padLeft(2, '0');
    return '$displayHour:$mm $period';
  }

  /// Adds minutes wrapping cleanly within `0..1439`.
  TimeOfDayKey addMinutesWrapped(int delta) {
    final wrapped = ((minutesOfDay + delta) % 1440 + 1440) % 1440;
    return TimeOfDayKey.fromMinutesOfDay(wrapped);
  }

  @override
  int compareTo(TimeOfDayKey other) => minutesOfDay.compareTo(other.minutesOfDay);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TimeOfDayKey && other.hour == hour && other.minute == minute);

  @override
  int get hashCode => minutesOfDay.hashCode;

  @override
  String toString() => iso;
}
