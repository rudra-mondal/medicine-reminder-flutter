/// Week start day preference (Saturday default for Bangladesh).
enum WeekStartDay {
  saturday(DateTime.saturday, 'Saturday'),
  sunday(DateTime.sunday, 'Sunday'),
  monday(DateTime.monday, 'Monday');

  const WeekStartDay(this.dartWeekday, this.label);

  /// Matches Dart's [DateTime.weekday] (Mon=1 .. Sun=7).
  final int dartWeekday;
  final String label;

  static WeekStartDay fromStorage(String? value) {
    return switch (value) {
      'sunday' => WeekStartDay.sunday,
      'monday' => WeekStartDay.monday,
      _ => WeekStartDay.saturday,
    };
  }

  String toStorage() => name;

  /// Returns 7 weekday labels ordered from this start day.
  List<String> shortDayHeaders() {
    const map = <int, String>{
      DateTime.monday: 'Mon',
      DateTime.tuesday: 'Tue',
      DateTime.wednesday: 'Wed',
      DateTime.thursday: 'Thu',
      DateTime.friday: 'Fri',
      DateTime.saturday: 'Sat',
      DateTime.sunday: 'Sun',
    };
    return List<String>.generate(7, (i) {
      final wd = ((dartWeekday - 1 + i) % 7) + 1;
      return map[wd]!;
    });
  }
}

/// Immutable calendar date (`YYYY-MM-DD`) using UTC integer day arithmetic.
///
/// Immune to Daylight Saving Time (23h / 25h days) and local timezone offset shifts.
class DateKey implements Comparable<DateKey> {
  const DateKey._(this.year, this.month, this.day, this.dayNumber);

  final int year;
  final int month;
  final int day;

  /// Days since Unix epoch UTC (`1970-01-01 == 0`).
  final int dayNumber;

  static const int _msPerDay = 86400000;
  static final RegExp _strictIso = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  /// Constructs a validated [DateKey] or throws [FormatException].
  factory DateKey(int year, int month, int day) {
    if (year < 1900 || year > 2199) {
      throw FormatException('Year out of supported range (1900-2199): $year');
    }
    if (month < 1 || month > 12) {
      throw FormatException('Invalid month: $month');
    }
    final maxDay = daysInMonth(year, month);
    if (day < 1 || day > maxDay) {
      throw FormatException('Invalid day $day for $year-$month (max $maxDay)');
    }
    final utc = DateTime.utc(year, month, day);
    final dn = utc.millisecondsSinceEpoch ~/ _msPerDay;
    return DateKey._(year, month, day, dn);
  }

  /// Creates a [DateKey] from the calendar fields of a local or UTC [DateTime].
  factory DateKey.fromDateTime(DateTime dt) => DateKey(dt.year, dt.month, dt.day);

  /// Creates a [DateKey] from a UTC day number.
  factory DateKey.fromDayNumber(int dayNumber) {
    final utc = DateTime.fromMillisecondsSinceEpoch(
      dayNumber * _msPerDay,
      isUtc: true,
    );
    return DateKey._(utc.year, utc.month, utc.day, dayNumber);
  }

  /// Strictly parses `YYYY-MM-DD`, returning `null` for any invalid date or format.
  static DateKey? tryParse(String? raw) {
    if (raw == null || !_strictIso.hasMatch(raw)) return null;
    final y = int.tryParse(raw.substring(0, 4));
    final m = int.tryParse(raw.substring(5, 7));
    final d = int.tryParse(raw.substring(8, 10));
    if (y == null || m == null || d == null) return null;
    try {
      return DateKey(y, m, d);
    } on FormatException {
      return null;
    }
  }

  /// Strictly parses `YYYY-MM-DD` or throws [FormatException].
  factory DateKey.parse(String raw) {
    final parsed = tryParse(raw);
    if (parsed == null) {
      throw FormatException('Invalid DateKey format: "$raw"');
    }
    return parsed;
  }

  static bool isLeapYear(int year) =>
      (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0);

  static int daysInMonth(int year, int month) {
    const table = <int>[31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
    if (month == 2 && isLeapYear(year)) return 29;
    return table[month - 1];
  }

  /// Returns Dart weekday (`1` = Monday .. `7` = Sunday).
  int get weekday {
    // 1970-01-01 (dayNumber 0) was Thursday (4).
    final zeroBased = ((dayNumber + 3) % 7 + 7) % 7;
    return zeroBased + 1;
  }

  DateKey addDays(int days) => DateKey.fromDayNumber(dayNumber + days);

  /// Exact integer calendar difference: `other - this`.
  int daysUntil(DateKey other) => other.dayNumber - dayNumber;

  /// Exact integer calendar difference: `this - anchor`.
  int daysSince(DateKey anchor) => dayNumber - anchor.dayNumber;

  DateKey get firstOfMonth => DateKey(year, month, 1);

  DateKey get lastOfMonth => DateKey(year, month, daysInMonth(year, month));

  /// Shifts to the first day of the month offset by [deltaMonths].
  DateKey addMonths(int deltaMonths) {
    final total = (year * 12 + (month - 1)) + deltaMonths;
    final targetYear = total ~/ 12;
    var targetMonth = (total % 12) + 1;
    if (total < 0 && total % 12 != 0) {
      final adjustedYear = (total - 11) ~/ 12;
      targetMonth = total - adjustedYear * 12 + 1;
      return DateKey(adjustedYear, targetMonth, 1);
    }
    return DateKey(targetYear, targetMonth, 1);
  }

  /// Returns the start date of the week containing this date for [weekStart].
  DateKey weekStartFor(WeekStartDay weekStart) {
    final offset = (weekday - weekStart.dartWeekday + 7) % 7;
    return addDays(-offset);
  }

  /// Returns a fixed 42-day (6 rows × 7 cols) grid starting on [weekStart].
  static List<DateKey> monthGrid42(int year, int month, WeekStartDay weekStart) {
    final first = DateKey(year, month, 1);
    final gridStart = first.weekStartFor(weekStart);
    return List<DateKey>.generate(42, (i) => gridStart.addDays(i));
  }

  /// Local wall-clock [DateTime] for this date at `(hour, minute)`.
  DateTime toLocalDateTime({int hour = 0, int minute = 0, int second = 0}) =>
      DateTime(year, month, day, hour, minute, second);

  /// Canonical ISO `YYYY-MM-DD`.
  String get iso {
    final y = year.toString().padLeft(4, '0');
    final m = month.toString().padLeft(2, '0');
    final d = day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  bool isBefore(DateKey other) => dayNumber < other.dayNumber;
  bool isAfter(DateKey other) => dayNumber > other.dayNumber;
  bool isOnOrBefore(DateKey other) => dayNumber <= other.dayNumber;
  bool isOnOrAfter(DateKey other) => dayNumber >= other.dayNumber;

  @override
  int compareTo(DateKey other) => dayNumber.compareTo(other.dayNumber);

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is DateKey && other.dayNumber == dayNumber);

  @override
  int get hashCode => dayNumber.hashCode;

  @override
  String toString() => iso;
}
