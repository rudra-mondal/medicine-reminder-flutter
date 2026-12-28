import '../../core/security/input_validator.dart';
import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';

enum DayOverrideType {
  skipDay,
  extraDose,
  shiftOut,
  shiftIn;

  static DayOverrideType fromStorage(String? value) {
    return DayOverrideType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => DayOverrideType.skipDay,
    );
  }
}

/// One-day schedule exception leaving the repeating medicine rule untouched.
class DayOverride {
  const DayOverride({
    required this.id,
    required this.medicineId,
    required this.overrideDate,
    this.timeKey,
    required this.overrideType,
    this.pairedOverrideId,
    this.linkedDate,
    this.unitsAmount,
    this.note = '',
    required this.createdAtMs,
  });

  final String id;
  final String medicineId;
  final DateKey overrideDate;

  /// Null means whole-day override (e.g., skip all doses on this date).
  final TimeOfDayKey? timeKey;
  final DayOverrideType overrideType;

  /// Links `shiftOut` and `shiftIn` pairs for clean non-destructive removal.
  final String? pairedOverrideId;
  final DateKey? linkedDate;

  /// Optional physical units consumed by an `extraDose` (defaults to medicine's `unitsPerDose`).
  final double? unitsAmount;
  final String note;
  final int createdAtMs;

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'medicineId': medicineId,
        'overrideDate': overrideDate.iso,
        'timeKey': timeKey?.iso,
        'overrideType': overrideType.name,
        'pairedOverrideId': pairedOverrideId,
        'linkedDate': linkedDate?.iso,
        'unitsAmount': unitsAmount,
        'note': note,
        'createdAtMs': createdAtMs,
      };

  factory DayOverride.fromJson(Map<String, Object?> json) {
    final rawId = json['id'];
    final rawMedId = json['medicineId'];
    final rawDate = json['overrideDate'];
    if (rawId is! String || rawId.trim().isEmpty) {
      throw const FormatException('Invalid override id.');
    }
    if (rawMedId is! String || rawMedId.trim().isEmpty) {
      throw const FormatException('Invalid override medicineId.');
    }
    if (rawDate is! String || rawDate.trim().isEmpty) {
      throw const FormatException('Invalid overrideDate.');
    }
    final rawUnits = json['unitsAmount'];
    final parsedUnits = rawUnits is num
        ? rawUnits.toDouble()
        : (rawUnits is String ? double.tryParse(rawUnits) : null);
    final rawPaired = json['pairedOverrideId'];
    return DayOverride(
      id: InputValidator.sanitizeText(rawId, maxLength: 64),
      medicineId: InputValidator.sanitizeText(rawMedId, maxLength: 64),
      overrideDate: DateKey.parse(rawDate),
      timeKey: TimeOfDayKey.tryParse(json['timeKey']?.toString()),
      overrideType:
          DayOverrideType.fromStorage(json['overrideType']?.toString()),
      pairedOverrideId: (rawPaired is String && rawPaired.trim().isNotEmpty)
          ? InputValidator.sanitizeText(rawPaired, maxLength: 64)
          : null,
      linkedDate: DateKey.tryParse(json['linkedDate']?.toString()),
      unitsAmount: (parsedUnits != null && parsedUnits.isFinite && parsedUnits > 0)
          ? parsedUnits
          : null,
      note: InputValidator.sanitizeText(
        json['note']?.toString() ?? '',
        maxLength: InputValidator.maxNotesLength,
        allowNewlines: true,
      ),
      createdAtMs: (json['createdAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}
