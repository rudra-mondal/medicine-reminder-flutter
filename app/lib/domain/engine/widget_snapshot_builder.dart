import 'dart:convert';
import '../../core/time/date_formatters.dart';
import '../../core/time/date_key.dart';
import '../models/app_settings.dart';
import '../models/day_override.dart';
import '../models/dose_log.dart';
import '../models/dose_slot.dart';
import '../models/medicine.dart';
import 'schedule_engine.dart';

/// Builds the ultra-compact JSON snapshot shared with native Kotlin widgets & receivers.
abstract final class WidgetSnapshotBuilder {
  static const int schemaVersion = 1;

  static Map<String, Object?> buildMap({
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required AppSettings settings,
    required DateTime now,
  }) {
    final today = DateKey.fromDateTime(now);
    final tomorrow = today.addDays(1);
    final weekStart = today.weekStartFor(settings.weekStartDay);

    final todaySummary = ScheduleEngine.resolveDay(
      date: today,
      medicines: medicines,
      overrides: overrides,
      logs: logs,
      now: now,
      overdueGraceMinutes: settings.overdueGraceMinutes,
    );

    final tomorrowSummary = ScheduleEngine.resolveDay(
      date: tomorrow,
      medicines: medicines,
      overrides: overrides,
      logs: logs,
      now: now,
      overdueGraceMinutes: settings.overdueGraceMinutes,
    );

    final weekDays = ScheduleEngine.resolveRange(
      start: weekStart,
      end: weekStart.addDays(6),
      medicines: medicines,
      overrides: overrides,
      logs: logs,
      now: now,
      overdueGraceMinutes: settings.overdueGraceMinutes,
    );

    final nextPending = todaySummary.doses.where((d) => d.isActionable).firstOrNull;

    return <String, Object?>{
      'schemaVersion': schemaVersion,
      'generatedAtMs': now.millisecondsSinceEpoch,
      'todayIso': today.iso,
      'todayDisplay': DateFormatters.shortDateWithDay(today),
      'weekStartDay': settings.weekStartDay.toStorage(),
      'todayStatus': todaySummary.status.name,
      'todayTotal': todaySummary.totalCount,
      'todayTaken': todaySummary.takenCount,
      'todayPending': todaySummary.pendingCount,
      'nextDose': nextPending == null ? null : _encodeDose(nextPending),
      'todayDoses': todaySummary.doses.take(8).map(_encodeDose).toList(),
      'tomorrowIso': tomorrow.iso,
      'tomorrowStatus': tomorrowSummary.status.name,
      'tomorrowTotal': tomorrowSummary.totalCount,
      'tomorrowSummary': _tomorrowLabel(tomorrowSummary),
      'weekStrip': weekDays.map((d) {
        return <String, Object?>{
          'dateIso': d.date.iso,
          'dayLabel': DateFormatters.weekdayShort(d.date.weekday).substring(0, 1),
          'dayLabel3': DateFormatters.weekdayShort(d.date.weekday),
          'dayNumber': d.date.day,
          'status': d.status.name,
          'isToday': d.date == today,
          'total': d.totalCount,
          'taken': d.takenCount,
          'hasOverride': d.hasOverride,
        };
      }).toList(),
    };
  }

  static String buildJson({
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required AppSettings settings,
    required DateTime now,
  }) =>
      jsonEncode(
        buildMap(
          medicines: medicines,
          overrides: overrides,
          logs: logs,
          settings: settings,
          now: now,
        ),
      );

  static Map<String, Object?> _encodeDose(ScheduledDoseInstance d) =>
      <String, Object?>{
        'medicineId': d.medicine.id,
        'medicineName': d.medicine.name,
        'dosageLabel': d.medicine.dosageLabel,
        'mealLabel': d.medicine.displayMealTiming,
        'colorHex': d.medicine.colorHex,
        'dateIso': d.date.iso,
        'timeIso': d.time.iso,
        'timeLabel': d.time.format12h(),
        'state': d.state.name,
        'isTaken': d.isTaken,
        'isSkipped': d.isSkipped,
        'snoozeMinutes': d.medicine.alertPolicy.snoozeMinutes,
        'takenAtMs': d.log?.status == DoseLogStatus.taken ? d.log!.actionAtMs : null,
      };

  static String _tomorrowLabel(DaySummary tomorrow) {
    if (tomorrow.status == DayStatus.empty) return 'No schedule set';
    if (tomorrow.status == DayStatus.paused) return 'Tomorrow: Paused';
    if (tomorrow.totalCount == 0) return 'Tomorrow: REST DAY';
    if (tomorrow.totalCount == 1) {
      final d = tomorrow.doses.first;
      return 'Tomorrow: ${d.medicine.name} at ${d.time.format12h()}';
    }
    return 'Tomorrow: TAKE (${tomorrow.totalCount} doses)';
  }
}
