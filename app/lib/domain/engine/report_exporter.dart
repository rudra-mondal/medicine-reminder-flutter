import '../../core/security/csv_sanitizer.dart';
import '../../core/time/date_formatters.dart';
import '../../core/time/date_key.dart';
import '../../l10n/app_strings.dart';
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
    String localeCode = 'en',
  }) {
    final l10n = AppL10n.ofCode(localeCode);
    final bn = l10n.isBangla;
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
      ..writeln(
        bn
            ? 'Medicine Reminder — ডাক্তারের জন্য রিপোর্ট'
            : 'MEDICINE REMINDER — DOCTOR VISIT SUMMARY',
      )
      ..writeln(
        '${bn ? 'তৈরির সময়' : 'Generated'}: ${bn ? '${l10n.shortDateWithDay(DateKey.fromDateTime(now))} ${DateFormatters.timeFromMs(now.millisecondsSinceEpoch)}' : DateFormatters.dateTimeFromMs(now.millisecondsSinceEpoch)}',
      )
      ..writeln(
        '${bn ? 'সময়কাল' : 'Period'}: ${bn ? '${l10n.shortDateWithDay(start)} – ${l10n.shortDateWithDay(end)}' : '${DateFormatters.mediumDate(start)} – ${DateFormatters.mediumDate(end)}'}',
      )
      ..writeln('--------------------------------------------------')
      ..writeln(
        bn
            ? 'নিয়মিত খাওয়ার হার: ${summary.adherencePercent == null ? 'প্রযোজ্য নয়' : '${summary.adherencePercent}%'}'
            : 'Adherence: ${summary.adherencePercent == null ? 'N/A (no due doses)' : '${summary.adherencePercent}%'}',
      )
      ..writeln(
        bn
            ? 'খাওয়া: ${summary.takenCount}  |  মিস: ${summary.missedCount}  |  বাদ: ${summary.skippedCount}  |  বাকি: ${summary.pendingCount}'
            : 'Taken: ${summary.takenCount}  |  Missed: ${summary.missedCount}  |  Skipped: ${summary.skippedCount}  |  Pending: ${summary.pendingCount}',
      )
      ..writeln(
        bn
            ? 'বিরতির দিন: ${summary.restDayCount}  |  টানা খাওয়া: ${summary.currentStreak} দিন  |  সেরা রেকর্ড: ${summary.bestStreak} দিন'
            : 'Rest Days: ${summary.restDayCount}  |  Current Streak: ${summary.currentStreak} days  |  Best Streak: ${summary.bestStreak} days',
      )
      ..writeln();

    if (summary.perMedicine.isNotEmpty) {
      buf.writeln(bn ? 'ওষুধ অনুযায়ী' : 'BY MEDICINE');
      for (final m in summary.perMedicine) {
        final pct = m.adherencePercent == null
            ? (bn ? 'প্রযোজ্য নয়' : 'N/A')
            : '${m.adherencePercent}%';
        buf.writeln(
          bn
              ? '- ${m.medicineName}: $pct (খাওয়া ${m.takenCount}, মিস ${m.missedCount}, বাদ ${m.skippedCount})'
              : '- ${m.medicineName}: $pct (Taken ${m.takenCount}, Missed ${m.missedCount}, Skipped ${m.skippedCount})',
        );
      }
      buf.writeln();
    }

    buf.writeln(bn ? 'প্রতিদিনের হিসাব' : 'DAY-BY-DAY LOG');
    var hadAnyRow = false;
    for (final day in days) {
      if (day.doses.isEmpty && !day.hasOverride) continue;
      hadAnyRow = true;
      buf.writeln(l10n.shortDateWithDay(day.date));
      if (day.doses.isEmpty) {
        buf.writeln(bn ? '  (এই দিন বিরতি রাখা হয়েছে)' : '  (Overridden REST DAY — no doses)');
        continue;
      }
      for (final d in day.doses) {
        final statusLabel = switch (d.state) {
          DoseState.taken => d.log != null
              ? (bn
                  ? 'খাওয়া হয়েছে (${DateFormatters.timeFromMs(d.log!.actionAtMs)})'
                  : 'TAKEN (${DateFormatters.timeFromMs(d.log!.actionAtMs)})')
              : (bn ? 'খাওয়া হয়েছে' : 'TAKEN'),
          DoseState.skipped => bn ? 'বাদ দেওয়া' : 'SKIPPED',
          DoseState.missed => bn ? 'মিস' : 'MISSED',
          DoseState.overdue => bn ? 'দেরি হয়েছে' : 'OVERDUE',
          DoseState.due => bn ? 'এখন সময়' : 'DUE',
          DoseState.snoozed => bn ? 'একটু পরে' : 'SNOOZED',
          DoseState.upcoming => bn ? 'এখনো সময় হয়নি' : 'UPCOMING',
        };
        final tag = d.isShiftedIn
            ? (bn ? ' [সরানো]' : ' [Shifted]')
            : (d.isOverrideExtra ? (bn ? ' [বাড়তি]' : ' [Extra]') : '');
        final dosage =
            d.medicine.dosageLabel.isNotEmpty ? ' (${d.medicine.dosageLabel})' : '';
        buf.writeln(
          '  ${d.time.format12h()} - ${d.medicine.name}$dosage$tag : $statusLabel',
        );
      }
    }

    if (!hadAnyRow) {
      buf.writeln(bn ? '  এই সময়ে কোনো ওষুধ নির্ধারিত ছিল না।' : '  No scheduled doses in this period.');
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
