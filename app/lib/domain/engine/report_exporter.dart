import '../../core/security/csv_sanitizer.dart';
import '../../core/time/date_formatters.dart';
import '../../core/time/date_key.dart';
import '../models/day_override.dart';
import '../models/dose_log.dart';
import '../models/dose_slot.dart';
import '../models/medicine.dart';
import 'adherence_engine.dart';
import 'schedule_engine.dart';

/// Generates offline printable plain-text and formula-safe CSV Doctor Visit Summaries.
abstract final class ReportExporter {
  static String buildPlainText({
    required DateKey start,
    required DateKey end,
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required DateTime now,
    String? filterMedicineId,
  }) {
    final summary = AdherenceEngine.computeRange(
      start: start,
      end: end,
      medicines: medicines,
      overrides: overrides,
      logs: logs,
      now: now,
      filterMedicineId: filterMedicineId,
    );
    final days = ScheduleEngine.resolveRange(
      start: start,
      end: end,
      medicines: medicines,
      overrides: overrides,
      logs: logs,
      now: now,
      filterMedicineId: filterMedicineId,
    );

    final buf = StringBuffer()
      ..writeln('MEDICINE REMINDER — DOCTOR VISIT SUMMARY')
      ..writeln('Generated: ${DateFormatters.dateTimeFromMs(now.millisecondsSinceEpoch)}')
      ..writeln('Period: ${DateFormatters.mediumDate(start)} to ${DateFormatters.mediumDate(end)}')
      ..writeln('--------------------------------------------------')
      ..writeln(
        'Adherence: ${summary.adherencePercent == null ? 'N/A (no due doses)' : '${summary.adherencePercent}%'}',
      )
      ..writeln(
        'Taken: ${summary.takenCount}  |  Missed: ${summary.missedCount}  |  Skipped: ${summary.skippedCount}  |  Pending: ${summary.pendingCount}',
      )
      ..writeln(
        'Rest Days: ${summary.restDayCount}  |  Current Streak: ${summary.currentStreak} days  |  Best Streak: ${summary.bestStreak} days',
      )
      ..writeln();

    if (summary.perMedicine.isNotEmpty) {
      buf.writeln('BY MEDICINE');
      for (final m in summary.perMedicine) {
        final pct = m.adherencePercent == null ? 'N/A' : '${m.adherencePercent}%';
        buf.writeln(
          '- ${m.medicineName}: $pct (Taken ${m.takenCount}, Missed ${m.missedCount}, Skipped ${m.skippedCount})',
        );
      }
      buf.writeln();
    }

    buf.writeln('DAY-BY-DAY LOG');
    var hadAnyRow = false;
    for (final day in days) {
      if (day.doses.isEmpty && !day.hasOverride) continue;
      hadAnyRow = true;
      buf.writeln(DateFormatters.shortDateWithDay(day.date));
      if (day.doses.isEmpty) {
        buf.writeln('  (Overridden REST DAY — no doses)');
        continue;
      }
      for (final d in day.doses) {
        final statusLabel = switch (d.state) {
          DoseState.taken =>
            d.log != null ? 'TAKEN (${DateFormatters.timeFromMs(d.log!.actionAtMs)})' : 'TAKEN',
          DoseState.skipped => 'SKIPPED',
          DoseState.missed => 'MISSED',
          DoseState.overdue => 'OVERDUE',
          DoseState.due => 'DUE',
          DoseState.snoozed => 'SNOOZED',
          DoseState.upcoming => 'UPCOMING',
        };
        final tag = d.isShiftedIn
            ? ' [Shifted]'
            : (d.isOverrideExtra ? ' [Extra]' : '');
        final dosage =
            d.medicine.dosageLabel.isNotEmpty ? ' (${d.medicine.dosageLabel})' : '';
        buf.writeln(
          '  ${d.time.format12h()} - ${d.medicine.name}$dosage$tag : $statusLabel',
        );
      }
    }

    if (!hadAnyRow) {
      buf.writeln('  No scheduled doses in this period.');
    }

    return buf.toString();
  }

  /// Generates RFC-4180 CSV with strict formula-injection neutralization.
  static String buildCsv({
    required DateKey start,
    required DateKey end,
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required DateTime now,
    String? filterMedicineId,
  }) {
    final days = ScheduleEngine.resolveRange(
      start: start,
      end: end,
      medicines: medicines,
      overrides: overrides,
      logs: logs,
      now: now,
      filterMedicineId: filterMedicineId,
    );

    final buf = StringBuffer()
      ..writeln(
        CsvSanitizer.encodeRow(<String>[
          'Date',
          'Scheduled Time',
          'Medicine',
          'Dosage',
          'Meal Timing',
          'Status',
          'Action Timestamp',
          'Override',
          'Source',
          'Note',
        ]),
      );

    for (final day in days) {
      for (final d in day.doses) {
        final actionTs =
            d.log != null ? DateFormatters.dateTimeFromMs(d.log!.actionAtMs) : '';
        final overrideTag = d.isShiftedIn
            ? 'Shifted'
            : (d.isOverrideExtra ? 'Extra Dose' : '');
        buf.writeln(
          CsvSanitizer.encodeRow(<String>[
            day.date.iso,
            d.time.iso,
            d.medicine.name,
            d.medicine.dosageLabel,
            d.medicine.displayMealTiming,
            d.state.name,
            actionTs,
            overrideTag,
            d.log?.source.name ?? '',
            d.hasOverrideNote.isNotEmpty ? d.hasOverrideNote : (d.log?.note ?? ''),
          ]),
        );
      }
    }

    return buf.toString();
  }
}
