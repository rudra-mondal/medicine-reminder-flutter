import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';
import '../models/day_override.dart';
import '../models/dose_log.dart';
import '../models/dose_slot.dart';
import '../models/medicine.dart';

/// Pure deterministic recurrence, override, and dose-state resolution engine.
///
/// Immune to DST transitions because all day differences use UTC integer math in [DateKey].
abstract final class ScheduleEngine {
  static const int defaultOverdueGraceMinutes = 60;

  /// Returns whether a medicine's base repeating rule matches [date] (ignoring overrides).
  static bool matchesBaseRecurrence(Medicine medicine, DateKey date) {
    if (date.isBefore(medicine.startDate)) return false;
    if (medicine.endDate != null && date.isAfter(medicine.endDate!)) {
      return false;
    }
    if (medicine.deletedAtMs != null) {
      final deletedDate = DateKey.fromDateTime(
        DateTime.fromMillisecondsSinceEpoch(medicine.deletedAtMs!),
      );
      if (date.isOnOrAfter(deletedDate)) return false;
    }

    return switch (medicine.recurrenceType) {
      RecurrenceType.daily => true,
      RecurrenceType.everyNDays => _matchesInterval(medicine, date),
      RecurrenceType.specificWeekdays =>
        WeekdayMask.matches(medicine.weekdaysMask, date.weekday),
    };
  }

  static bool _matchesInterval(Medicine medicine, DateKey date) {
    final interval = medicine.intervalDays <= 0 ? 1 : medicine.intervalDays;
    final diff = date.daysSince(medicine.anchorDate);
    // Euclidean modulo handles dates strictly between startDate and a future anchorDate.
    final mod = ((diff % interval) + interval) % interval;
    return mod == 0;
  }

  /// Whether [medicine] is paused on [date].
  static bool isPausedOn(Medicine medicine, DateKey date) {
    if (!medicine.isPaused) return false;
    if (medicine.pausedFrom == null) return true;
    return date.isOnOrAfter(medicine.pausedFrom!);
  }

  /// Resolves the complete [DaySummary] for [date] across [medicines] (or a single filter).
  static DaySummary resolveDay({
    required DateKey date,
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required DateTime now,
    String? filterMedicineId,
    int overdueGraceMinutes = defaultOverdueGraceMinutes,
  }) {
    final today = DateKey.fromDateTime(now);
    final filteredMeds = filterMedicineId == null
        ? medicines
        : medicines.where((m) => m.id == filterMedicineId).toList();

    // Consider non-deleted medicines OR deleted medicines that have historical data on this date.
    final relevantMeds = filteredMeds.where((m) {
      if (!m.isDeleted) return true;
      final delDate = DateKey.fromDateTime(
        DateTime.fromMillisecondsSinceEpoch(m.deletedAtMs!),
      );
      return date.isBefore(delDate);
    }).toList();

    // Index overrides and logs for O(1) lookup.
    final overridesByMed = <String, List<DayOverride>>{};
    for (final ov in overrides) {
      if (ov.overrideDate == date) {
        overridesByMed.putIfAbsent(ov.medicineId, () => <DayOverride>[]).add(ov);
      }
    }

    final latestLogByKey = indexLatestLogs(logs);

    final instances = <ScheduledDoseInstance>[];
    var anyOverride = false;
    var anyPaused = false;
    var anyActiveMedicine = false;

    for (final med in relevantMeds) {
      if (!med.isDeleted) {
        final withinCourse = date.isOnOrAfter(med.startDate) &&
            (med.endDate == null || date.isOnOrBefore(med.endDate!));
        if (withinCourse) {
          anyActiveMedicine = true;
        } else if (date.isAfter(med.startDate) && med.endDate != null) {
          // Completed course still exists, just inactive on this date.
        } else {
          // Not started yet — still consider app non-empty if medicine exists.
          anyActiveMedicine = true;
        }
      }

      final medOverrides = overridesByMed[med.id] ?? const <DayOverride>[];
      if (medOverrides.isNotEmpty) anyOverride = true;

      final paused = isPausedOn(med, date);
      if (paused && matchesBaseRecurrence(med, date)) {
        anyPaused = true;
      }

      final slotMap = <TimeOfDayKey, _SlotMeta>{};

      // Step 1: Base recurrence slots (only if not paused).
      if (!paused && matchesBaseRecurrence(med, date)) {
        for (final t in med.doseTimes) {
          slotMap[t] = const _SlotMeta();
        }
      }

      // Step 2: Whole-day skip removes base slots.
      final wholeDaySkip = medOverrides.any(
        (o) => o.overrideType == DayOverrideType.skipDay && o.timeKey == null,
      );
      if (wholeDaySkip) {
        slotMap.clear();
      }

      // Step 3: Per-slot skips and shifts out.
      for (final ov in medOverrides) {
        if ((ov.overrideType == DayOverrideType.skipDay ||
                ov.overrideType == DayOverrideType.shiftOut) &&
            ov.timeKey != null) {
          slotMap.remove(ov.timeKey);
        }
      }

      // Step 4: Extra doses and shifts in (deduplicated per timeKey).
      for (final ov in medOverrides) {
        if (ov.overrideType == DayOverrideType.extraDose ||
            ov.overrideType == DayOverrideType.shiftIn) {
          final time = ov.timeKey ??
              (med.doseTimes.isNotEmpty ? med.doseTimes.first : TimeOfDayKey(8, 0));
          final existing = slotMap[time];
          slotMap[time] = _SlotMeta(
            isOverrideExtra: ov.overrideType == DayOverrideType.extraDose ||
                (existing?.isOverrideExtra ?? false),
            isShiftedIn: ov.overrideType == DayOverrideType.shiftIn ||
                (existing?.isShiftedIn ?? false),
            linkedDate: ov.linkedDate ?? existing?.linkedDate,
            note: ov.note.isNotEmpty ? ov.note : (existing?.note ?? ''),
          );
        }
      }

      // Step 5: Resolve status for each active slot.
      final sortedTimes = slotMap.keys.toList()..sort();
      for (final time in sortedTimes) {
        final meta = slotMap[time]!;
        final key = '${med.id}|${date.iso}|${time.iso}';
        final log = latestLogByKey[key];
        final state = _resolveDoseState(
          date: date,
          time: time,
          today: today,
          now: now,
          log: log,
          overdueGraceMinutes: overdueGraceMinutes,
        );
        instances.add(
          ScheduledDoseInstance(
            medicine: med,
            date: date,
            time: time,
            state: state,
            log: log,
            isOverrideExtra: meta.isOverrideExtra,
            isShiftedIn: meta.isShiftedIn,
            linkedDate: meta.linkedDate,
            hasOverrideNote: meta.note,
          ),
        );
      }
    }

    // Sort chronologically by time, then medicine sortOrder, then name.
    instances.sort((a, b) {
      final tc = a.time.compareTo(b.time);
      if (tc != 0) return tc;
      final sc = a.medicine.sortOrder.compareTo(b.medicine.sortOrder);
      if (sc != 0) return sc;
      return a.medicine.name.toLowerCase().compareTo(b.medicine.name.toLowerCase());
    });

    final status = _computeDayStatus(
      date: date,
      today: today,
      doses: instances,
      anyActiveMedicine: anyActiveMedicine ||
          relevantMeds.any((m) => !m.isDeleted),
      anyPaused: anyPaused,
    );

    return DaySummary(
      date: date,
      status: status,
      doses: instances,
      hasOverride: anyOverride,
      hasPausedMedicine: anyPaused,
    );
  }

  /// Resolves an inclusive date range efficiently.
  static List<DaySummary> resolveRange({
    required DateKey start,
    required DateKey end,
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required DateTime now,
    String? filterMedicineId,
    int overdueGraceMinutes = defaultOverdueGraceMinutes,
  }) {
    if (end.isBefore(start)) return const <DaySummary>[];
    final count = start.daysUntil(end) + 1;
    return List<DaySummary>.generate(count, (i) {
      return resolveDay(
        date: start.addDays(i),
        medicines: medicines,
        overrides: overrides,
        logs: logs,
        now: now,
        filterMedicineId: filterMedicineId,
        overdueGraceMinutes: overdueGraceMinutes,
      );
    });
  }

  /// Indexes the winning latest [DoseLog] per `(medicineId|date|time)` instance key.
  ///
  /// Tie-breaker: higher `actionAtMs`, then higher `revision`.
  static Map<String, DoseLog> indexLatestLogs(List<DoseLog> logs) {
    final map = <String, DoseLog>{};
    for (final log in logs) {
      final key = log.instanceKey;
      final prev = map[key];
      if (prev == null ||
          log.actionAtMs > prev.actionAtMs ||
          (log.actionAtMs == prev.actionAtMs && log.revision >= prev.revision)) {
        map[key] = log;
      }
    }
    return map;
  }

  static DoseState _resolveDoseState({
    required DateKey date,
    required TimeOfDayKey time,
    required DateKey today,
    required DateTime now,
    required DoseLog? log,
    required int overdueGraceMinutes,
  }) {
    if (log != null) {
      switch (log.status) {
        case DoseLogStatus.taken:
          return DoseState.taken;
        case DoseLogStatus.skipped:
          return DoseState.skipped;
        case DoseLogStatus.snoozed:
          final until = log.snoozeUntilMs;
          if (until != null && now.millisecondsSinceEpoch < until) {
            return DoseState.snoozed;
          }
          // Snooze expired — fall through to due/overdue/missed.
          break;
        case DoseLogStatus.undone:
          break;
      }
    }

    if (date.isBefore(today)) return DoseState.missed;
    if (date.isAfter(today)) return DoseState.upcoming;

    // Today: compare current wall clock to scheduled slot time + grace window.
    final slotDt = date.toLocalDateTime(hour: time.hour, minute: time.minute);
    final overdueAt = slotDt.add(Duration(minutes: overdueGraceMinutes));
    if (now.isAfter(overdueAt)) return DoseState.overdue;
    if (!now.isBefore(slotDt)) return DoseState.due;
    return DoseState.upcoming;
  }

  static DayStatus _computeDayStatus({
    required DateKey date,
    required DateKey today,
    required List<ScheduledDoseInstance> doses,
    required bool anyActiveMedicine,
    required bool anyPaused,
  }) {
    if (doses.isEmpty) {
      if (!anyActiveMedicine) return DayStatus.empty;
      if (anyPaused) return DayStatus.paused;
      return DayStatus.restDay;
    }

    final total = doses.length;
    final taken = doses.where((d) => d.state == DoseState.taken).length;
    final skipped = doses.where((d) => d.state == DoseState.skipped).length;
    final overdue = doses.where((d) => d.state == DoseState.overdue).length;
    final missed = doses.where((d) => d.state == DoseState.missed).length;

    if (taken == total) return DayStatus.allTaken;
    if (skipped == total) return DayStatus.skipped;
    if (taken > 0 && taken + skipped == total) return DayStatus.allTaken;
    if (taken > 0) return DayStatus.partial;

    if (date.isBefore(today) || missed > 0) return DayStatus.missed;
    if (date.isAfter(today)) return DayStatus.upcomingTake;
    if (overdue > 0) return DayStatus.overdue;
    return DayStatus.takeToday;
  }
}

class _SlotMeta {
  const _SlotMeta({
    this.isOverrideExtra = false,
    this.isShiftedIn = false,
    this.linkedDate,
    this.note = '',
  });

  final bool isOverrideExtra;
  final bool isShiftedIn;
  final DateKey? linkedDate;
  final String note;
}
