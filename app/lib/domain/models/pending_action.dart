import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';
import 'dose_log.dart';

/// Action queued by native Kotlin (widget button, notification action, or alarm)
/// while Flutter is closed, reconciled idempotently on next app resume.
class PendingNativeAction {
  const PendingNativeAction({
    required this.actionId,
    required this.medicineId,
    required this.scheduledDate,
    required this.scheduledTime,
    required this.status,
    required this.timestampMs,
    this.snoozeUntilMs,
    required this.source,
  });

  final String actionId;
  final String medicineId;
  final DateKey scheduledDate;
  final TimeOfDayKey scheduledTime;
  final DoseLogStatus status;
  final int timestampMs;
  final int? snoozeUntilMs;
  final DoseActionSource source;

  static PendingNativeAction? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final map = raw.cast<Object?, Object?>();
    final actionId = map['actionId']?.toString().trim() ?? '';
    final medicineId = map['medicineId']?.toString().trim() ?? '';
    final date = DateKey.tryParse(map['scheduledDate']?.toString());
    final time = TimeOfDayKey.tryParse(map['scheduledTime']?.toString());
    final tsRaw = map['timestampMs'];
    final ts = tsRaw is num ? tsRaw.toInt() : null;
    if (actionId.isEmpty ||
        medicineId.isEmpty ||
        date == null ||
        time == null ||
        ts == null ||
        ts <= 0) {
      return null;
    }
    final statusRaw = map['status']?.toString();
    if (statusRaw != 'taken' &&
        statusRaw != 'skipped' &&
        statusRaw != 'snoozed' &&
        statusRaw != 'undone') {
      return null;
    }
    final snoozeRaw = map['snoozeUntilMs'];
    return PendingNativeAction(
      actionId: actionId,
      medicineId: medicineId,
      scheduledDate: date,
      scheduledTime: time,
      status: DoseLogStatus.fromStorage(statusRaw),
      timestampMs: ts,
      snoozeUntilMs: snoozeRaw is num ? snoozeRaw.toInt() : null,
      source: DoseActionSource.fromStorage(map['source']?.toString()),
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
        'actionId': actionId,
        'medicineId': medicineId,
        'scheduledDate': scheduledDate.iso,
        'scheduledTime': scheduledTime.iso,
        'status': status.name,
        'timestampMs': timestampMs,
        'snoozeUntilMs': snoozeUntilMs,
        'source': source.name,
      };
}
