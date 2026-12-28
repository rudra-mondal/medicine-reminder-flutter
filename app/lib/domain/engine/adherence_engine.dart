import '../../core/time/date_key.dart';
import '../models/calendar_models.dart';
import '../models/day_override.dart';
import '../models/dose_log.dart';
import '../models/dose_slot.dart';
import '../models/medicine.dart';
import 'schedule_engine.dart';

/// Pure offline adherence & streak analytics engine.
///
/// Streak design for alternating schedules:
/// - `restDay`, `paused`, and fully `skipped` days neither increment NOR break a streak.
/// - Only scheduled `TAKE` days count: all due doses `taken` => +1, any `missed` => reset.
/// - Today still pending does not prematurely break an active streak from previous days.
abstract final class AdherenceEngine {
  static AdherenceSummary computeRange({
    required DateKey start,
    required DateKey end,
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required DateTime now,
    String? filterMedicineId,
    int overdueGraceMinutes = ScheduleEngine.defaultOverdueGraceMinutes,
    Map<String, QuantityCourseProjection>? precomputedProjections,
    Map<String, DoseLog>? precomputedLogs,
  }) {
    final today = DateKey.fromDateTime(now);
    final days = ScheduleEngine.resolveRange(
      start: start,
      end: end,
      medicines: medicines,
      overrides: overrides,
      logs: logs,
      now: now,
      filterMedicineId: filterMedicineId,
      overdueGraceMinutes: overdueGraceMinutes,
      precomputedProjections: precomputedProjections,
      precomputedLogs: precomputedLogs,
    );

    var taken = 0;
    var missed = 0;
    var skipped = 0;
    var pending = 0;
    var restDays = 0;

    // Single-pass per-medicine aggregation (eliminates 1 + N resolveRange calls!).
    final medLookup = <String, Medicine>{
      for (final m in medicines)
        if (filterMedicineId != null ? m.id == filterMedicineId : !m.isDeleted)
          m.id: m,
    };
    final statsAcc = <String, _MedAcc>{
      for (final entry in medLookup.entries) entry.key: _MedAcc(entry.value),
    };

    for (final day in days) {
      if (day.status == DayStatus.restDay) {
        restDays++;
        continue;
      }
      final dayMedStatuses = <String, _DayMedTallies>{};
      for (final d in day.doses) {
        final medId = d.medicine.id;
        final isCountedInOverall = filterMedicineId != null || !d.medicine.isDeleted;
        if (isCountedInOverall) {
          switch (d.state) {
            case DoseState.taken:
              taken++;
            case DoseState.missed:
              missed++;
            case DoseState.skipped:
              skipped++;
            case DoseState.upcoming:
            case DoseState.due:
            case DoseState.snoozed:
            case DoseState.overdue:
              pending++;
          }
        }
        final acc = statsAcc[medId];
        if (acc != null) {
          final dt = dayMedStatuses.putIfAbsent(medId, () => _DayMedTallies());
          dt.total++;
          switch (d.state) {
            case DoseState.taken:
              acc.taken++;
              dt.taken++;
            case DoseState.missed:
              acc.missed++;
              dt.missed++;
            case DoseState.skipped:
              acc.skipped++;
              dt.skipped++;
            case DoseState.upcoming:
            case DoseState.due:
            case DoseState.snoozed:
            case DoseState.overdue:
              acc.pending++;
          }
        }
      }

      if (!day.date.isAfter(today)) {
        for (final entry in dayMedStatuses.entries) {
          final acc = statsAcc[entry.key]!;
          final dt = entry.value;
          if (dt.skipped == dt.total) continue;
          if (dt.taken == dt.total || (dt.taken > 0 && dt.taken + dt.skipped == dt.total)) {
            acc.runningStreak++;
            if (acc.runningStreak > acc.bestStreak) {
              acc.bestStreak = acc.runningStreak;
            }
          } else if (day.date == today && dt.missed == 0) {
            continue;
          } else {
            acc.runningStreak = 0;
          }
        }
      }
    }

    final (currentStreak, bestStreak) = _computeStreaks(days, today);

    final perMed = statsAcc.values
        .map(
          (a) => MedicineAdherenceStats(
            medicineId: a.med.id,
            medicineName: a.med.name,
            colorHex: a.med.colorHex,
            takenCount: a.taken,
            missedCount: a.missed,
            skippedCount: a.skipped,
            pendingCount: a.pending,
            currentStreak: a.runningStreak,
            bestStreak: a.bestStreak,
          ),
        )
        .toList();

    // Sort lowest adherence first (with items having data ahead of empty items).
    perMed.sort((a, b) {
      final ar = a.adherenceRate;
      final br = b.adherenceRate;
      if (ar == null && br == null) return a.medicineName.compareTo(b.medicineName);
      if (ar == null) return 1;
      if (br == null) return -1;
      return ar.compareTo(br);
    });

    return AdherenceSummary(
      takenCount: taken,
      missedCount: missed,
      skippedCount: skipped,
      pendingCount: pending,
      restDayCount: restDays,
      currentStreak: currentStreak,
      bestStreak: bestStreak,
      perMedicine: perMed,
    );
  }

  static (int current, int best) _computeStreaks(
    List<DaySummary> days,
    DateKey today,
  ) {
    var running = 0;
    var best = 0;

    for (final day in days) {
      if (day.date.isAfter(today)) break;
      if (day.doses.isEmpty) continue; // rest day / paused / empty

      final allSkipped = day.skippedCount == day.totalCount;
      if (allSkipped) continue;

      if (day.status == DayStatus.allTaken) {
        running++;
        if (running > best) best = running;
      } else if (day.date == today && day.missedCount == 0) {
        // Today is still in progress: don't prematurely reset yesterday's streak.
        continue;
      } else {
        running = 0;
      }
    }

    return (running, best);
  }
}

class _MedAcc {
  _MedAcc(this.med);
  final Medicine med;
  int taken = 0;
  int missed = 0;
  int skipped = 0;
  int pending = 0;
  int runningStreak = 0;
  int bestStreak = 0;
}

class _DayMedTallies {
  int total = 0;
  int taken = 0;
  int missed = 0;
  int skipped = 0;
}
