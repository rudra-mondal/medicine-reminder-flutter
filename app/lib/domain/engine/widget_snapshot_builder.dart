import 'dart:convert';
import '../../core/time/date_key.dart';
import '../../l10n/app_strings.dart';
import '../models/app_settings.dart';
import '../models/day_override.dart';
import '../models/dose_log.dart';
import '../models/dose_slot.dart';
import '../models/medicine.dart';
import 'schedule_engine.dart';

/// Builds the compact, localized JSON snapshot shared with native Kotlin widgets & receivers.
abstract final class WidgetSnapshotBuilder {
  static const int schemaVersion = 3;
  static const int cacheHorizonDays = 30;

  static Map<String, Object?> buildMap({
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required AppSettings settings,
    required DateTime now,
  }) {
    final l10n = AppL10n.ofCode(settings.localeCode);
    final today = DateKey.fromDateTime(now);
    final weekStart = today.weekStartFor(settings.weekStartDay);
    final cacheEnd = today.addDays(cacheHorizonDays);

    final cachedDays = ScheduleEngine.resolveRange(
      start: weekStart,
      end: cacheEnd,
      medicines: medicines,
      overrides: overrides,
      logs: logs,
      now: now,
      overdueGraceMinutes: settings.overdueGraceMinutes,
    );
    final byIso = <String, DaySummary>{
      for (final d in cachedDays) d.date.iso: d,
    };

    final todaySummary = byIso[today.iso] ??
        ScheduleEngine.resolveDay(
          date: today,
          medicines: medicines,
          overrides: overrides,
          logs: logs,
          now: now,
          overdueGraceMinutes: settings.overdueGraceMinutes,
        );

    final weekDays = List<DaySummary>.generate(
      7,
      (i) => byIso[weekStart.addDays(i).iso]!,
    );

    final nextPending = todaySummary.doses.where((d) => d.isActionable).firstOrNull;
    final completedDoseKeys = <String>[];
    final dayCache = <String, Object?>{};
    for (final d in cachedDays) {
      final isPast = d.date.isBefore(today);
      for (final dose in d.doses) {
        if (dose.isTaken || dose.isSkipped) {
          completedDoseKeys.add('${dose.medicine.id}|${dose.date.iso}|${dose.time.iso}');
        }
      }
      dayCache[d.date.iso] = <String, Object?>{
        'dateIso': d.date.iso,
        'display': l10n.shortDateWithDay(d.date),
        'dayLabel': l10n.weekdayCompact2(d.date.weekday),
        'dayLabel3': l10n.weekdayShort(d.date.weekday),
        'dayNumber': d.date.day,
        'status': d.status.name,
        'total': d.totalCount,
        'taken': d.takenCount,
        'pending': d.pendingCount,
        'hasOverride': d.hasOverride,
        'dotColors': _dedupDotColors(d),
        if (!isPast)
          'doses': d.doses.map((dose) => _encodeDose(dose, l10n)).toList(),
      };
    }

    return <String, Object?>{
      'schemaVersion': schemaVersion,
      'localeCode': l10n.localeCode,
      'isDarkMode': settings.isDarkMode,
      'hideOnLockScreen': settings.hideOnLockScreen,
      'overdueGraceMinutes': settings.overdueGraceMinutes,
      'generatedAtMs': now.millisecondsSinceEpoch,
      'todayIso': today.iso,
      'todayDisplay': l10n.shortDateWithDay(today),
      'weekStartDay': settings.weekStartDay.toStorage(),
      'todayStatus': todaySummary.status.name,
      'todayTotal': todaySummary.totalCount,
      'todayTaken': todaySummary.takenCount,
      'todayPending': todaySummary.pendingCount,
      'completedDoseKeys': completedDoseKeys,
      'strings': l10n.nativeWidgetStrings(),
      'nextDose': nextPending == null ? null : _encodeDose(nextPending, l10n),
      'todayDoses':
          todaySummary.doses.map((d) => _encodeDose(d, l10n)).toList(),
      'weekStrip': weekDays.map((d) {
        return <String, Object?>{
          'dateIso': d.date.iso,
          'dayLabel': l10n.weekdayCompact2(d.date.weekday),
          'dayLabel3': l10n.weekdayShort(d.date.weekday),
          'dayNumber': d.date.day,
          'status': d.status.name,
          'isToday': d.date == today,
          'total': d.totalCount,
          'taken': d.takenCount,
          'hasOverride': d.hasOverride,
          'dotColors': _dedupDotColors(d),
        };
      }).toList(),
      'dayCache': dayCache,
    };
  }

  static List<int> _dedupDotColors(DaySummary d) {
    final seenMedIds = <String>{};
    final colors = <int>[];
    for (final dose in d.doses) {
      if (seenMedIds.add(dose.medicine.id)) {
        colors.add(dose.medicine.colorHex);
      }
    }
    return colors;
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

  static Map<String, Object?> _encodeDose(
    ScheduledDoseInstance d,
    AppL10n l10n,
  ) {
    final unitText =
        '${formatUnitAmount(d.effectiveUnits)} ${l10n.unitLabel(d.medicine.effectiveUnitType)}';
    final mealOrInstr = d.medicine.pillShape.isOral
        ? l10n.mealLabel(
            d.effectiveMealTiming,
            custom: d.effectiveMealTimingCustom,
            bela: d.effectiveBela,
          )
        : (d.instruction.isNotEmpty
            ? d.instruction
            : l10n.belaLabel(d.effectiveBela));
    return <String, Object?>{
      'medicineId': d.medicine.id,
      'medicineName': d.medicine.name,
      'dosageLabel':
          d.medicine.dosageLabel.isNotEmpty ? d.medicine.dosageLabel : unitText,
      'mealLabel': mealOrInstr,
      'bela': d.effectiveBela.name,
      'belaLabel': l10n.belaLabel(d.effectiveBela),
      'reminderEnabled': d.reminderEnabled,
      'colorHex': d.medicine.colorHex,
      'dateIso': d.date.iso,
      'timeIso': d.time.iso,
      'timeLabel': d.reminderEnabled
          ? d.time.format12h()
          : l10n.belaLabel(d.effectiveBela),
      'state': d.state.name,
      'isTaken': d.isTaken,
      'isSkipped': d.isSkipped,
      'snoozeMinutes': d.medicine.alertPolicy.snoozeMinutes,
      'takenAtMs':
          d.log?.status == DoseLogStatus.taken ? d.log!.actionAtMs : null,
    };
  }
}
