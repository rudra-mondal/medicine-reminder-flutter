/// RFC-4180 CSV encoder with spreadsheet formula-injection neutralization.
abstract final class CsvSanitizer {
  static const String _formulaTriggers = '=+-@\t\r';

  /// Neutralizes leading formula characters and wraps safely in CSV quotes if needed.
  static String escapeField(String? raw) {
    var value = raw ?? '';
    if (value.isNotEmpty && _formulaTriggers.contains(value[0])) {
      value = "'$value";
    }
    final needsQuotes = value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r');
    if (needsQuotes) {
      value = '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  static String encodeRow(Iterable<String?> fields) =>
      fields.map(escapeField).join(',');
}
