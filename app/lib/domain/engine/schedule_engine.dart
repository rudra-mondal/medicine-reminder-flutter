import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';
import '../models/day_override.dart';
import '../models/dose_log.dart';
import '../models/dose_slot.dart';
import '../models/medicine.dart';

/// Projected timeline & remaining-supply summary for a quantity-based medicine course.
class QuantityCourseProjection {
  const QuantityCourseProjection({
    required this.totalUnits,
    required this.takenUnits,
    required this.remainingUnits,
    required this.plannedDosesCount,
    required this.projectedEndDate,
    required this.isCompleted,
    required this.slotUnitsByDateTimeKey,
    required this.lastActiveDate,
  });

  final double totalUnits;
  final double takenUnits;
  final double remainingUnits;
  final int plannedDosesCount;

  /// Dynamically computed date of the final unit-consuming dose (null if beyond 5-year cap).
  final DateKey? projectedEndDate;

  /// True once logged `taken` units reach or exceed [totalUnits].
  final bool isCompleted;

  /// Maps `"yyyy-MM-dd|HH:mm"` -> effective physical units for every active/skipped/extra slot.
  final Map<String, double> slotUnitsByDateTimeKey;

  /// Furthest date containing any active, skipped, or extra-override slot.
  final DateKey? lastActiveDate;

  double? unitsFor(DateKey date, TimeOfDayKey time) =>
      slotUnitsByDateTimeKey['${date.iso}|${time.iso}'];
}

/// Pure deterministic recurrence, override, quantity-course & dose-state resolution engine.
///
/// Immune to DST transitions because all day differences use UTC integer math in [DateKey].
abstract final class ScheduleEngine {
  static const int defaultOverdueGraceMinutes = 60;
  static const int maxQuantityProjectionDays = 1825; // 5-year safety horizon

  static int _toMilli(double units) => (units * 1000.0).round();

  static double _fromMilli(int milli) => milli / 1000.0;

  /// Returns whether a medicine's base repeating rule matches [date] (ignoring overrides).
  /// When [ignoreEndDate] is `true`, skips the fixed `endDate` check (used by quantity courses).
  static bool matchesBaseRecurrence(
    Medicine medicine,
    DateKey date, {
    bool ignoreEndDate = false,
  }) {
    if (date.isBefore(medicine.startDate)) return false;
    if (!ignoreEndDate &&
        !medicine.isQuantityCourse &&
        medicine.endDate != null &&
        date.isAfter(medicine.endDate!)) {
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

  /// Computes a live milli-unit-accurate projection for a quantity-based medicine course.
  ///
  /// Rules:
  /// - `extraDose` overrides (even before `startDate`!) consume supply and pull the end date earlier.
  /// - `skipped` logs & `skipDay` overrides do NOT consume supply, pushing the end date forward.
  /// - `shiftOut` / `shiftIn` preserve supply 1-for-1 across the moved date.
  /// - `isCompleted` turns true as soon as logged `taken` units >= `totalQuantity`.
  static QuantityCourseProjection projectQuantityCourse({
    required Medicine medicine,
    required List<DayOverride> overrides,
    required Map<String, DoseLog> latestLogByKey,
  }) {
    final totalMilli = _toMilli(medicine.totalQuantity ?? 0);
    final perDoseMilli = _toMilli(medicine.unitsPerDose > 0 ? medicine.unitsPerDose : 1.0);
    final safePerDoseMilli = perDoseMilli <= 0 ? 1000 : perDoseMilli;

    final medOverridesByDate = <DateKey, List<DayOverride>>{};
    DateKey walkStart = medicine.startDate;
    DateKey lastSpecialDate = medicine.startDate;

    for (final ov in overrides) {
      if (ov.medicineId != medicine.id) continue;
      medOverridesByDate.putIfAbsent(ov.overrideDate, () => <DayOverride>[]).add(ov);
      if (ov.overrideType == DayOverrideType.extraDose ||
          ov.overrideType == DayOverrideType.shiftIn) {
        if (ov.overrideDate.isBefore(walkStart)) walkStart = ov.overrideDate;
        if (ov.overrideDate.isAfter(lastSpecialDate)) lastSpecialDate = ov.overrideDate;
      }
    }

    for (final log in latestLogByKey.values) {
      if (log.medicineId != medicine.id) continue;
      if (log.status == DoseLogStatus.taken || log.status == DoseLogStatus.skipped) {
        if (log.scheduledDate.isAfter(lastSpecialDate)) {
          lastSpecialDate = log.scheduledDate;
        }
      }
    }

    DateKey? deletedDate;
    if (medicine.deletedAtMs != null) {
      deletedDate = DateKey.fromDateTime(
        DateTime.fromMillisecondsSinceEpoch(medicine.deletedAtMs!),
      );
    }

    var remainingMilli = totalMilli;
    var takenMilli = 0;
    var plannedCount = 0;
    DateKey? projectedEndDate;
    DateKey? lastActiveDate;
    var exhausted = remainingMilli <= 0;
    final slotUnits = <String, double>{};

    for (var i = 0; i < maxQuantityProjectionDays; i++) {
      final date = walkStart.addDays(i);
      if (deletedDate != null && date.isOnOrAfter(deletedDate)) break;
      if (exhausted && date.isAfter(lastSpecialDate)) break;

      final dayOverrides = medOverridesByDate[date] ?? const <DayOverride>[];
      final paused = isPausedOn(medicine, date);

      final slotMeta = <TimeOfDayKey, _SlotMeta>{};
      if (!paused && matchesBaseRecurrence(medicine, date, ignoreEndDate: true)) {
        for (final t in medicine.doseTimes) {
          slotMeta[t] = const _SlotMeta();
        }
      }
      if (dayOverrides.any((o) => o.overrideType == DayOverrideType.skipDay && o.timeKey == null)) {
        slotMeta.clear();
      }
      for (final ov in dayOverrides) {
        if ((ov.overrideType == DayOverrideType.skipDay ||
                ov.overrideType == DayOverrideType.shiftOut) &&
            ov.timeKey != null) {
          slotMeta.remove(ov.timeKey);
        }
      }
      for (final ov in dayOverrides) {
        if (ov.overrideType == DayOverrideType.extraDose ||
            ov.overrideType == DayOverrideType.shiftIn) {
          final t = ov.timeKey ??
              (medicine.doseTimes.isNotEmpty ? medicine.doseTimes.first : TimeOfDayKey(8, 0));
          final prev = slotMeta[t];
          slotMeta[t] = _SlotMeta(
            isOverrideExtra: ov.overrideType == DayOverrideType.extraDose ||
                (prev?.isOverrideExtra ?? false),
            isShiftedIn: ov.overrideType == DayOverrideType.shiftIn ||
                (prev?.isShiftedIn ?? false),
            linkedDate: ov.linkedDate ?? prev?.linkedDate,
            unitsAmount: ov.overrideType == DayOverrideType.extraDose
                ? (ov.unitsAmount ?? prev?.unitsAmount)
                : prev?.unitsAmount,
            note: ov.note.isNotEmpty ? ov.note : (prev?.note ?? ''),
          );
        }
      }

      final sortedTimes = slotMeta.keys.toList()..sort();
      for (final time in sortedTimes) {
        final meta = slotMeta[time]!;
        final dtKey = '${date.iso}|${time.iso}';
        final logKey = '${medicine.id}|$dtKey';
        final log = latestLogByKey[logKey];
        final isExplicitOverride = meta.isOverrideExtra || meta.isShiftedIn;
        final desiredMilli = meta.unitsAmount != null && meta.unitsAmount! > 0
            ? _toMilli(meta.unitsAmount!)
            : safePerDoseMilli;

        // Skipped slots remain visible (with Undo) and do NOT consume pill supply!
        if (log?.status == DoseLogStatus.skipped) {
          slotUnits[dtKey] = _fromMilli(desiredMilli);
          lastActiveDate = date;
          continue;
        }

        // Taken slots always remain visible & count toward takenUnits.
        if (log?.status == DoseLogStatus.taken) {
          final allocated = (!isExplicitOverride && remainingMilli > 0 && remainingMilli < desiredMilli)
              ? remainingMilli
              : desiredMilli;
          slotUnits[dtKey] = _fromMilli(allocated);
          takenMilli += allocated;
          remainingMilli -= allocated;
          plannedCount++;
          lastActiveDate = date;
          if (!exhausted && remainingMilli <= 0) {
            exhausted = true;
            projectedEndDate = date;
          }
          continue;
        }

        // Pending/upcoming/missed slots: hide normal base slots once supply is exhausted,
        // while always honoring explicit user-added extra/shifted overrides.
        if (exhausted && !isExplicitOverride) {
          continue;
        }

        final allocated = (!isExplicitOverride && remainingMilli > 0 && remainingMilli < desiredMilli)
            ? remainingMilli
            : desiredMilli;
        slotUnits[dtKey] = _fromMilli(allocated);
        remainingMilli -= allocated;
        plannedCount++;
        lastActiveDate = date;
        if (!exhausted && remainingMilli <= 0) {
          exhausted = true;
          projectedEndDate = date;
        }
      }
    }

    final remainingToTakeMilli = totalMilli - takenMilli;
    return QuantityCourseProjection(
      totalUnits: _fromMilli(totalMilli),
      takenUnits: _fromMilli(takenMilli),
      remainingUnits: _fromMilli(remainingToTakeMilli < 0 ? 0 : remainingToTakeMilli),
      plannedDosesCount: plannedCount,
      projectedEndDate: projectedEndDate,
      isCompleted: takenMilli >= totalMilli && totalMilli > 0,
      slotUnitsByDateTimeKey: slotUnits,
      lastActiveDate: lastActiveDate,
    );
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
    Map<String, QuantityCourseProjection>? precomputedProjections,
    Map<String, DoseLog>? precomputedLogs,
  }) {
    final today = DateKey.fromDateTime(now);
    final filteredMeds = filterMedicineId == null
        ? medicines
        : medicines.where((m) => m.id == filterMedicineId).toList();

    final relevantMeds = filteredMeds.where((m) {
      if (!m.isDeleted) return true;
      final delDate = DateKey.fromDateTime(
        DateTime.fromMillisecondsSinceEpoch(m.deletedAtMs!),
      );
      return date.isBefore(delDate);
    }).toList();

    final overridesByMed = <String, List<DayOverride>>{};
    for (final ov in overrides) {
      if (ov.overrideDate == date) {
        overridesByMed.putIfAbsent(ov.medicineId, () => <DayOverride>[]).add(ov);
      }
    }

    final latestLogByKey = precomputedLogs ?? indexLatestLogs(logs);

    final instances = <ScheduledDoseInstance>[];
    var anyOverride = false;
    var anyPaused = false;
    var anyActiveMedicine = false;

    for (final med in relevantMeds) {
      QuantityCourseProjection? projection;
      if (med.isQuantityCourse) {
        projection = precomputedProjections?[med.id] ??
            projectQuantityCourse(
              medicine: med,
              overrides: overrides,
              latestLogByKey: latestLogByKey,
            );
      }

      if (!med.isDeleted) {
        final withinCourse = med.isQuantityCourse
            ? (date.isOnOrAfter(med.startDate) && !projection!.isCompleted)
            : (date.isOnOrAfter(med.startDate) &&
                (med.endDate == null || date.isOnOrBefore(med.endDate!)));
        if (withinCourse) {
          anyActiveMedicine = true;
        } else if (date.isAfter(med.startDate) &&
            (med.endDate != null || (med.isQuantityCourse && projection!.isCompleted))) {
          // Completed course still exists, just inactive on this date.
        } else {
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
            unitsAmount: ov.overrideType == DayOverrideType.extraDose
                ? (ov.unitsAmount ?? existing?.unitsAmount)
                : existing?.unitsAmount,
            note: ov.note.isNotEmpty ? ov.note : (existing?.note ?? ''),
          );
        }
      }

      // Step 5: Filter quantity-based courses & resolve status for each active slot.
      final sortedTimes = slotMap.keys.toList()..sort();
      for (final time in sortedTimes) {
        final meta = slotMap[time]!;
        double? effectiveUnits = meta.unitsAmount;
        if (projection != null) {
          final projectedUnits = projection.unitsFor(date, time);
          if (projectedUnits == null) continue;
          effectiveUnits = projectedUnits;
        }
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
            unitsAmount: effectiveUnits,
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

  /// Resolves an inclusive date range efficiently (precomputing quantity projections once).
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
    final latestLogs = indexLatestLogs(logs);
    final projections = <String, QuantityCourseProjection>{};
    for (final m in medicines) {
      if (filterMedicineId != null && m.id != filterMedicineId) continue;
      if (m.isQuantityCourse) {
        projections[m.id] = projectQuantityCourse(
          medicine: m,
          overrides: overrides,
          latestLogByKey: latestLogs,
        );
      }
    }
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
        precomputedProjections: projections,
        precomputedLogs: latestLogs,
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
          break;
        case DoseLogStatus.undone:
          break;
      }
    }

    if (date.isBefore(today)) return DoseState.missed;
    if (date.isAfter(today)) return DoseState.upcoming;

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
    this.unitsAmount,
    this.note = '',
  });

  final bool isOverrideExtra;
  final bool isShiftedIn;
  final DateKey? linkedDate;
  final double? unitsAmount;
  final String note;
}
