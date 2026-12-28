import '../../core/security/input_validator.dart';
import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';

enum DoseLogStatus {
  taken,
  skipped,
  snoozed,
  undone;

  static DoseLogStatus fromStorage(String? value) {
    return DoseLogStatus.values.firstWhere(
      (e) => e.name == value,
      orElse: () => DoseLogStatus.undone,
    );
  }
}

enum DoseActionSource {
  app,
  calendar,
  notification,
  widget,
  alarm;

  static DoseActionSource fromStorage(String? value) {
    return DoseActionSource.values.firstWhere(
      (e) => e.name == value,
      orElse: () => DoseActionSource.app,
    );
  }
}

/// Persisted intake action for one scheduled `(medicineId, date, time)` dose.
class DoseLog {
  const DoseLog({
    required this.id,
    required this.medicineId,
    required this.scheduledDate,
    required this.scheduledTime,
    required this.status,
    required this.actionAtMs,
    this.snoozeUntilMs,
    this.unitsTaken,
    this.source = DoseActionSource.app,
    this.clientActionId,
    this.revision = 1,
    this.note = '',
  });

  final String id;
  final String medicineId;
  final DateKey scheduledDate;
  final TimeOfDayKey scheduledTime;
  final DoseLogStatus status;
  final int actionAtMs;
  final int? snoozeUntilMs;
  final double? unitsTaken;
  final DoseActionSource source;
  final String? clientActionId;
  final int revision;
  final String note;

  String get instanceKey =>
      '$medicineId|${scheduledDate.iso}|${scheduledTime.iso}';

  DoseLog copyWith({
    DoseLogStatus? status,
    int? actionAtMs,
    int? snoozeUntilMs,
    bool clearSnooze = false,
    double? unitsTaken,
    DoseActionSource? source,
    String? clientActionId,
    int? revision,
    String? note,
  }) {
    return DoseLog(
      id: id,
      medicineId: medicineId,
      scheduledDate: scheduledDate,
      scheduledTime: scheduledTime,
      status: status ?? this.status,
      actionAtMs: actionAtMs ?? this.actionAtMs,
      snoozeUntilMs: clearSnooze ? null : (snoozeUntilMs ?? this.snoozeUntilMs),
      unitsTaken: unitsTaken ?? this.unitsTaken,
      source: source ?? this.source,
      clientActionId: clientActionId ?? this.clientActionId,
      revision: revision ?? this.revision,
      note: note ?? this.note,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'medicineId': medicineId,
        'scheduledDate': scheduledDate.iso,
        'scheduledTime': scheduledTime.iso,
        'status': status.name,
        'actionAtMs': actionAtMs,
        'snoozeUntilMs': snoozeUntilMs,
        'unitsTaken': unitsTaken,
        'source': source.name,
        'clientActionId': clientActionId,
        'revision': revision,
        'note': note,
      };

  factory DoseLog.fromJson(Map<String, Object?> json) {
    final rawId = json['id'];
    final rawMedId = json['medicineId'];
    final rawDate = json['scheduledDate'];
    final rawTime = json['scheduledTime'];
    if (rawId is! String || rawId.trim().isEmpty) {
      throw const FormatException('Invalid dose log id.');
    }
    if (rawMedId is! String || rawMedId.trim().isEmpty) {
      throw const FormatException('Invalid dose log medicineId.');
    }
    if (rawDate is! String || rawDate.trim().isEmpty) {
      throw const FormatException('Invalid dose log scheduledDate.');
    }
    if (rawTime is! String || rawTime.trim().isEmpty) {
      throw const FormatException('Invalid dose log scheduledTime.');
    }
    final rawUnits = json['unitsTaken'];
    final parsedUnits = rawUnits is num ? rawUnits.toDouble() : null;
    final rawClientId = json['clientActionId'];
    return DoseLog(
      id: InputValidator.sanitizeText(rawId, maxLength: 64),
      medicineId: InputValidator.sanitizeText(rawMedId, maxLength: 64),
      scheduledDate: DateKey.parse(rawDate),
      scheduledTime: TimeOfDayKey.parse(rawTime),
      status: DoseLogStatus.fromStorage(json['status']?.toString()),
      actionAtMs: (json['actionAtMs'] as num?)?.toInt() ?? 0,
      snoozeUntilMs: (json['snoozeUntilMs'] as num?)?.toInt(),
      unitsTaken: (parsedUnits != null && parsedUnits.isFinite && parsedUnits > 0)
          ? parsedUnits
          : null,
      source: DoseActionSource.fromStorage(json['source']?.toString()),
      clientActionId: (rawClientId is String && rawClientId.trim().isNotEmpty)
          ? InputValidator.sanitizeText(rawClientId, maxLength: 64)
          : null,
      revision: ((json['revision'] as num?)?.toInt() ?? 1).clamp(1, 1000000),
      note: InputValidator.sanitizeText(
        json['note']?.toString() ?? '',
        maxLength: InputValidator.maxNotesLength,
        allowNewlines: true,
      ),
    );
  }
}
