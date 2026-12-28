/// RFC-4180 CSV encoder with spreadsheet formula-injection neutralization.
abstract final class CsvSanitizer {
  static const String _formulaTriggers = '=+-@\t\r\n\uFF1D\uFF0B\uFF0D\uFF20';

  /// Strips leading ASCII/Unicode whitespace, NBSP, ZWSP, BOM when checking formula prefixes.
  static bool _startsWithFormulaTrigger(String value) {
    if (value.isEmpty) return false;
    var i = 0;
    while (i < value.length) {
      final cu = value.codeUnitAt(i);
      if (cu == 0x20 || // space
          cu == 0xA0 || // NBSP
          cu == 0xFEFF || // BOM
          cu == 0x200B || // ZWSP
          cu == 0x200C || // ZWNJ
          cu == 0x200D || // ZWJ
          cu == 0x202F || // narrow NBSP
          cu == 0x3000) { // ideographic space
        i++;
        continue;
      }
      return _formulaTriggers.contains(value[i]);
    }
    return false;
  }

  /// Neutralizes leading formula characters (including after leading whitespace/NBSP/ZWSP/BOM,
  /// newline triggers, and fullwidth `＝＋－＠`) and wraps safely in CSV quotes if needed.
  static String escapeField(String? raw) {
    var value = raw ?? '';
    if (_startsWithFormulaTrigger(value) ||
        value.contains('\n') && _formulaTriggers.contains(value.trimLeft().isEmpty ? '' : value.trimLeft()[0])) {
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
