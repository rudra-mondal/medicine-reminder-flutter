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
  final DateKey? projectedEndDate;
  final bool isCompleted;
  final Map<String, double> slotUnitsByDateTimeKey;
  final DateKey? lastActiveDate;

  double? unitsFor(DateKey date, TimeOfDayKey time) =>
      slotUnitsByDateTimeKey['${date.iso}|${time.iso}'];
}

/// Active phase metadata for a multi-step tapering medicine on a given date.
class ActivePhaseInfo {
  const ActivePhaseInfo({
    required this.phase,
    required this.index,
    required this.count,
    required this.phaseStart,
  });

  final SchedulePhase phase;
  final int index; // 0-based
  final int count;
  final DateKey phaseStart;
}

/// Pure deterministic recurrence, multi-phase taper, per-bela slot, quantity-course & override engine.
///
/// Immune to DST transitions because all day differences use UTC integer math in [DateKey].
abstract final class ScheduleEngine {
  static const int defaultOverdueGraceMinutes = 60;
  static const int maxQuantityProjectionDays = 1825; // 5-year safety horizon

  static int _toMilli(double units) => (units * 1000.0).round();
  static double _fromMilli(int milli) => milli / 1000.0;

  static int _daysInMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;

  /// Resolves which taper phase covers [date], or `null` for non-phased / out-of-range dates.
  static ActivePhaseInfo? activePhaseFor(Medicine medicine, DateKey date) {
    if (!medicine.hasPhases) return null;
    if (date.isBefore(medicine.startDate)) return null;
    final phases = medicine.phases!;
    var cursor = medicine.startDate;
    for (var i = 0; i < phases.length; i++) {
      final p = phases[i];
      final days = p.durationDays.clamp(1, 365);
      final end = cursor.addDays(days - 1);
      if (!date.isBefore(cursor) && !date.isAfter(end)) {
        return ActivePhaseInfo(
          phase: p,
          index: i,
          count: phases.length,
          phaseStart: cursor,
        );
      }
      cursor = end.addDays(1);
    }
    return null;
  }

  static bool _matchesRecurrencePattern({
    required RecurrenceType type,
    required int intervalDays,
    required int weekdaysMask,
    required int? cycleOnDays,
    required int? cycleOffDays,
    required List<int>? monthlyDays,
    required bool clampMonthEnd,
    required DateKey anchorDate,
    required DateKey date,
  }) {
    return switch (type) {
      RecurrenceType.daily => true,
      RecurrenceType.everyNDays => () {
          final interval = intervalDays <= 0 ? 1 : intervalDays;
          final diff = date.daysSince(anchorDate);
          final mod = ((diff % interval) + interval) % interval;
          return mod == 0;
        }(),
      RecurrenceType.specificWeekdays => WeekdayMask.matches(weekdaysMask, date.weekday),
      RecurrenceType.cycleOnOff => () {
          final on = (cycleOnDays ?? 21).clamp(1, 365);
          final off = (cycleOffDays ?? 7).clamp(1, 365);
          final period = on + off;
          final diff = date.daysSince(anchorDate);
          final pos = ((diff % period) + period) % period;
          return pos < on;
        }(),
      RecurrenceType.monthlyDays => () {
          if (monthlyDays == null || monthlyDays.isEmpty) return false;
          final lastDay = _daysInMonth(date.year, date.month);
          for (final target in monthlyDays) {
            if (target < 1 || target > 31) continue;
            final effectiveDay = (clampMonthEnd && target > lastDay) ? lastDay : target;
            if (date.day == effectiveDay) return true;
          }
          return false;
        }(),
    };
  }

  /// Returns whether a medicine's base rule (or active taper phase) matches [date].
  static bool matchesBaseRecurrence(
    Medicine medicine,
    DateKey date, {
    bool ignoreEndDate = false,
  }) {
    if (date.isBefore(medicine.startDate)) return false;
    if (medicine.deletedAtMs != null) {
      final deletedDate = DateKey.fromDateTime(
        DateTime.fromMillisecondsSinceEpoch(medicine.deletedAtMs!),
      );
      if (date.isOnOrAfter(deletedDate)) return false;
    }

    if (medicine.hasPhases) {
      final ap = activePhaseFor(medicine, date);
      if (ap == null) return false;
      final p = ap.phase;
      return _matchesRecurrencePattern(
        type: p.recurrenceType,
        intervalDays: p.intervalDays,
        weekdaysMask: p.weekdaysMask,
        cycleOnDays: null,
        cycleOffDays: null,
        monthlyDays: null,
        clampMonthEnd: true,
        anchorDate: ap.phaseStart,
        date: date,
      );
    }

    if (!ignoreEndDate && !medicine.isQuantityCourse) {
      final staticEnd = medicine.effectiveStaticEndDate;
      if (staticEnd != null && date.isAfter(staticEnd)) return false;
    }

    return _matchesRecurrencePattern(
      type: medicine.recurrenceType,
      intervalDays: medicine.intervalDays,
      weekdaysMask: medicine.weekdaysMask,
      cycleOnDays: medicine.cycleOnDays,
      cycleOffDays: medicine.cycleOffDays,
      monthlyDays: medicine.monthlyDays,
      clampMonthEnd: medicine.clampMonthEnd,
      anchorDate: medicine.anchorDate,
      date: date,
    );
  }

  /// Returns the effective slot configs for [date] (respecting active taper phase if any).
  static List<DoseSlotConfig> slotsForDate(Medicine medicine, DateKey date) {
    final ap = activePhaseFor(medicine, date);
    if (ap != null) return DoseSlotConfig.normalize(ap.phase.slots);
    return medicine.effectiveSlots;
  }

  /// Whether [medicine] is paused on [date].
  static bool isPausedOn(Medicine medicine, DateKey date) {
    if (!medicine.isPaused) return false;
    if (medicine.pausedFrom == null) return true;
    return date.isOnOrAfter(medicine.pausedFrom!);
  }

  /// Live milli-unit-accurate projection for a quantity-based medicine course.
  /// Handles variable per-bela `units` (`1+0+0.5` = `1.5/day`), extra doses (even before `startDate`),
  /// skipped doses/days (extend end date!), and fractional final doses.
  static QuantityCourseProjection projectQuantityCourse({
    required Medicine medicine,
    required List<DayOverride> overrides,
    required Map<String, DoseLog> latestLogByKey,
  }) {
    final totalMilli = _toMilli(medicine.totalQuantity ?? 0);
    final defaultSlotMilli =
        _toMilli(medicine.unitsPerDose > 0 ? medicine.unitsPerDose : 1.0);
    final safeDefaultMilli = defaultSlotMilli <= 0 ? 1000 : defaultSlotMilli;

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
        for (final s in slotsForDate(medicine, date)) {
          slotMeta[s.time] = _SlotMeta(config: s, unitsAmount: s.units);
        }
      }
      if (dayOverrides
          .any((o) => o.overrideType == DayOverrideType.skipDay && o.timeKey == null)) {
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
          final fallbackSlot = medicine.effectiveSlots.first;
          final t = ov.timeKey ?? fallbackSlot.time;
          final prev = slotMeta[t];
          slotMeta[t] = _SlotMeta(
            config: prev?.config,
            isOverrideExtra: ov.overrideType == DayOverrideType.extraDose ||
                (prev?.isOverrideExtra ?? false),
            isShiftedIn: ov.overrideType == DayOverrideType.shiftIn ||
                (prev?.isShiftedIn ?? false),
            linkedDate: ov.linkedDate ?? prev?.linkedDate,
            unitsAmount: ov.overrideType == DayOverrideType.extraDose
                ? (ov.unitsAmount ?? prev?.unitsAmount ?? fallbackSlot.units)
                : (prev?.unitsAmount ?? fallbackSlot.units),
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
        final desiredUnits = meta.unitsAmount ?? meta.config?.units;
        final desiredMilli = (desiredUnits != null && desiredUnits > 0)
            ? _toMilli(desiredUnits)
            : safeDefaultMilli;

        // Skipped slots remain visible (with Undo) and do NOT consume pill supply!
        if (log?.status == DoseLogStatus.skipped) {
          final displayMilli = (!isExplicitOverride &&
                  remainingMilli > 0 &&
                  remainingMilli < desiredMilli)
              ? remainingMilli
              : desiredMilli;
          slotUnits[dtKey] = _fromMilli(displayMilli);
          lastActiveDate = date;
          continue;
        }

        if (log?.status == DoseLogStatus.taken) {
          final loggedMilli = (log?.unitsTaken != null && log!.unitsTaken! > 0)
              ? _toMilli(log.unitsTaken!)
              : null;
          final allocated = loggedMilli ??
              ((!isExplicitOverride &&
                      remainingMilli > 0 &&
                      remainingMilli < desiredMilli)
                  ? remainingMilli
                  : desiredMilli);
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

        if (exhausted && !isExplicitOverride) continue;

        final allocated = (!isExplicitOverride &&
                remainingMilli > 0 &&
                remainingMilli < desiredMilli)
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

    // Include orphaned taken logs (e.g. after skipDay or time edit) in takenUnits total.
    final accountedKeys = slotUnits.keys
        .map((dtKey) => '${medicine.id}|$dtKey')
        .toSet();
    for (final entry in latestLogByKey.entries) {
      final log = entry.value;
      if (log.medicineId != medicine.id) continue;
      if (log.status != DoseLogStatus.taken) continue;
      if (accountedKeys.contains(entry.key)) continue;
      final orphanUnits = (log.unitsTaken != null && log.unitsTaken! > 0)
          ? log.unitsTaken!
          : medicine.unitsPerDose;
      takenMilli += _toMilli(orphanUnits);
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

    final latestLogByKey = precomputedLogs ?? indexLatestLogs(logs);

    final relevantMeds = filteredMeds.where((m) {
      if (!m.isDeleted) return true;
      final delDate = DateKey.fromDateTime(
        DateTime.fromMillisecondsSinceEpoch(m.deletedAtMs!),
      );
      if (date.isBefore(delDate)) return true;
      if (date == delDate) {
        // Retain same-day taken/skipped history if user took a dose and archived later that day.
        final prefix = '${m.id}|${date.iso}|';
        return latestLogByKey.entries.any(
          (e) =>
              e.key.startsWith(prefix) &&
              (e.value.status == DoseLogStatus.taken ||
                  e.value.status == DoseLogStatus.skipped),
        );
      }
      return false;
    }).toList();

    final overridesByMed = <String, List<DayOverride>>{};
    for (final ov in overrides) {
      if (ov.overrideDate == date) {
        overridesByMed.putIfAbsent(ov.medicineId, () => <DayOverride>[]).add(ov);
      }
    }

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

      final staticEnd = med.effectiveStaticEndDate;
      if (!med.isDeleted) {
        final withinCourse = med.isQuantityCourse
            ? (date.isOnOrAfter(med.startDate) &&
                (!projection!.isCompleted ||
                    (projection.lastActiveDate != null &&
                        date.isOnOrBefore(projection.lastActiveDate!))))
            : (date.isOnOrAfter(med.startDate) &&
                (staticEnd == null || date.isOnOrBefore(staticEnd)));
        if (withinCourse) {
          anyActiveMedicine = true;
        }
      }

      final medOverrides = overridesByMed[med.id] ?? const <DayOverride>[];
      if (medOverrides.isNotEmpty) anyOverride = true;

      final paused = isPausedOn(med, date);
      if (paused && matchesBaseRecurrence(med, date)) {
        anyPaused = true;
      }

      final activePhase = activePhaseFor(med, date);
      final slotMap = <TimeOfDayKey, _SlotMeta>{};

      if (med.isDeleted) {
        // Only keep same-day logs that were already marked taken/skipped before archiving.
        final delDate = DateKey.fromDateTime(
          DateTime.fromMillisecondsSinceEpoch(med.deletedAtMs!),
        );
        if (date == delDate) {
          for (final s in slotsForDate(med, date)) {
            final log = latestLogByKey['${med.id}|${date.iso}|${s.time.iso}'];
            if (log != null &&
                (log.status == DoseLogStatus.taken ||
                    log.status == DoseLogStatus.skipped)) {
              slotMap[s.time] = _SlotMeta(config: s, unitsAmount: s.units);
            }
          }
        } else if (matchesBaseRecurrence(med, date)) {
          for (final s in slotsForDate(med, date)) {
            slotMap[s.time] = _SlotMeta(config: s, unitsAmount: s.units);
          }
        }
      } else if (!paused && matchesBaseRecurrence(med, date)) {
        for (final s in slotsForDate(med, date)) {
          slotMap[s.time] = _SlotMeta(config: s, unitsAmount: s.units);
        }
      } else if (paused && matchesBaseRecurrence(med, date)) {
        // Keep same-day taken/skipped doses visible even after pausing later the same day.
        for (final s in slotsForDate(med, date)) {
          final log = latestLogByKey['${med.id}|${date.iso}|${s.time.iso}'];
          if (log != null &&
              (log.status == DoseLogStatus.taken ||
                  log.status == DoseLogStatus.skipped)) {
            slotMap[s.time] = _SlotMeta(config: s, unitsAmount: s.units);
          }
        }
      }

      final wholeDaySkip = medOverrides.any(
        (o) => o.overrideType == DayOverrideType.skipDay && o.timeKey == null,
      );
      if (wholeDaySkip) slotMap.clear();

      for (final ov in medOverrides) {
        if ((ov.overrideType == DayOverrideType.skipDay ||
                ov.overrideType == DayOverrideType.shiftOut) &&
            ov.timeKey != null) {
          slotMap.remove(ov.timeKey);
        }
      }

      for (final ov in medOverrides) {
        if (ov.overrideType == DayOverrideType.extraDose ||
            ov.overrideType == DayOverrideType.shiftIn) {
          final fallbackSlot = med.effectiveSlots.first;
          final time = ov.timeKey ?? fallbackSlot.time;
          final existing = slotMap[time];
          final resolvedUnits = ov.unitsAmount ??
              existing?.unitsAmount ??
              fallbackSlot.units;
          slotMap[time] = _SlotMeta(
            config: existing?.config,
            isOverrideExtra: ov.overrideType == DayOverrideType.extraDose ||
                (existing?.isOverrideExtra ?? false),
            isShiftedIn: ov.overrideType == DayOverrideType.shiftIn ||
                (existing?.isShiftedIn ?? false),
            linkedDate: ov.linkedDate ?? existing?.linkedDate,
            unitsAmount: resolvedUnits,
            note: ov.note.isNotEmpty ? ov.note : (existing?.note ?? ''),
          );
        }
      }

      final sortedTimes = slotMap.keys.toList()..sort();
      for (final time in sortedTimes) {
        final meta = slotMap[time]!;
        final cfg = meta.config;
        double? effectiveUnits = meta.unitsAmount ?? cfg?.units;
        if (projection != null) {
          final projectedUnits = projection.unitsFor(date, time);
          if (projectedUnits == null) continue;
          effectiveUnits = projectedUnits;
        }
        final key = '${med.id}|${date.iso}|${time.iso}';
        final log = latestLogByKey[key];
        final reminderEnabled = cfg?.reminderEnabled ??
            (med.alertPolicy.hasAnyAlert && med.effectiveSlots.any((s) => s.reminderEnabled));
        final state = _resolveDoseState(
          date: date,
          time: time,
          today: today,
          now: now,
          log: log,
          overdueGraceMinutes: overdueGraceMinutes,
          reminderEnabled: reminderEnabled,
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
            bela: cfg?.bela ?? Bela.inferFromTime(time),
            reminderEnabled: reminderEnabled,
            mealTiming: cfg?.mealTiming ?? med.mealTiming,
            mealTimingCustom: cfg?.mealTimingCustom ?? med.mealTimingCustom,
            mealOffsetMinutes: cfg?.mealOffsetMinutes ?? 0,
            instruction: cfg?.instruction ?? '',
            phaseIndex: activePhase?.index,
            phaseCount: activePhase?.count,
          ),
        );
      }
    }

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
      anyActiveMedicine: anyActiveMedicine,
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

  static List<DaySummary> resolveRange({
    required DateKey start,
    required DateKey end,
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required DateTime now,
    String? filterMedicineId,
    int overdueGraceMinutes = defaultOverdueGraceMinutes,
    Map<String, QuantityCourseProjection>? precomputedProjections,
    Map<String, DoseLog>? precomputedLogs,
  }) {
    if (end.isBefore(start)) return const <DaySummary>[];
    final latestLogs = precomputedLogs ?? indexLatestLogs(logs);
    final projections = precomputedProjections ?? <String, QuantityCourseProjection>{};
    if (precomputedProjections == null) {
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
    required bool reminderEnabled,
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

    // When no alarm/reminder is set for this bela, keep today calm (no scary overdue warning!).
    if (!reminderEnabled) return DoseState.upcoming;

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
    this.config,
    this.isOverrideExtra = false,
    this.isShiftedIn = false,
    this.linkedDate,
    this.unitsAmount,
    this.note = '',
  });

  final DoseSlotConfig? config;
  final bool isOverrideExtra;
  final bool isShiftedIn;
  final DateKey? linkedDate;
  final double? unitsAmount;
  final String note;
}
