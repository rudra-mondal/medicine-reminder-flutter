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
    );

    var taken = 0;
    var missed = 0;
    var skipped = 0;
    var pending = 0;
    var restDays = 0;

    for (final day in days) {
      if (day.status == DayStatus.restDay) {
        restDays++;
        continue;
      }
      for (final d in day.doses) {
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
    }

    final (currentStreak, bestStreak) = _computeStreaks(days, today);

    // Per-medicine breakdown.
    final activeMeds = filterMedicineId != null
        ? medicines.where((m) => m.id == filterMedicineId).toList()
        : medicines.where((m) => !m.isDeleted).toList();

    final perMed = <MedicineAdherenceStats>[];
    for (final med in activeMeds) {
      final medDays = ScheduleEngine.resolveRange(
        start: start,
        end: end,
        medicines: <Medicine>[med],
        overrides: overrides,
        logs: logs,
        now: now,
        overdueGraceMinutes: overdueGraceMinutes,
      );
      var mTaken = 0;
      var mMissed = 0;
      var mSkipped = 0;
      var mPending = 0;
      for (final day in medDays) {
        for (final d in day.doses) {
          switch (d.state) {
            case DoseState.taken:
              mTaken++;
            case DoseState.missed:
              mMissed++;
            case DoseState.skipped:
              mSkipped++;
            case DoseState.upcoming:
            case DoseState.due:
            case DoseState.snoozed:
            case DoseState.overdue:
              mPending++;
          }
        }
      }
      final (mCur, mBest) = _computeStreaks(medDays, today);
      perMed.add(
        MedicineAdherenceStats(
          medicineId: med.id,
          medicineName: med.name,
          colorHex: med.colorHex,
          takenCount: mTaken,
          missedCount: mMissed,
          skippedCount: mSkipped,
          pendingCount: mPending,
          currentStreak: mCur,
          bestStreak: mBest,
        ),
      );
    }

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
