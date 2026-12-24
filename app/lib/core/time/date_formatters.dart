import 'date_key.dart';
import 'time_of_day_key.dart';

/// Pure-Dart date & time formatters (zero heavy ICU / `intl` dependency).
abstract final class DateFormatters {
  static const List<String> _monthsFull = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  static const List<String> _monthsShort = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static const List<String> _weekdaysFull = <String>[
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  static const List<String> _weekdaysShort = <String>[
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  static String monthYear(int year, int month) =>
      '${_monthsFull[month - 1]} $year';

  static String monthShort(int month) => _monthsShort[month - 1];

  static String weekdayFull(int dartWeekday) => _weekdaysFull[dartWeekday - 1];

  static String weekdayShort(int dartWeekday) => _weekdaysShort[dartWeekday - 1];

  /// e.g. `Fri, 25 Dec`
  static String shortDateWithDay(DateKey date) =>
      '${weekdayShort(date.weekday)}, ${date.day} ${monthShort(date.month)}';

  /// e.g. `25 Dec 2026`
  static String mediumDate(DateKey date) =>
      '${date.day} ${monthShort(date.month)} ${date.year}';

  /// e.g. `Friday, 25 December 2026`
  static String fullDate(DateKey date) =>
      '${weekdayFull(date.weekday)}, ${date.day} ${_monthsFull[date.month - 1]} ${date.year}';

  /// Relative label (`Today`, `Yesterday`, `Tomorrow`) or short date.
  static String relativeLabel(DateKey date, DateKey today) {
    final diff = today.daysUntil(date);
    return switch (diff) {
      0 => 'Today',
      -1 => 'Yesterday',
      1 => 'Tomorrow',
      _ => shortDateWithDay(date),
    };
  }

  /// Formats an epoch millisecond timestamp as local `8:14 AM`.
  static String timeFromMs(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    return TimeOfDayKey.fromDateTime(dt).format12h();
  }

  /// Formats an epoch millisecond timestamp as `25 Dec 2026, 8:14 AM`.
  static String dateTimeFromMs(int epochMs) {
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final dk = DateKey.fromDateTime(dt);
    final tk = TimeOfDayKey.fromDateTime(dt);
    return '${mediumDate(dk)}, ${tk.format12h()}';
  }
}
