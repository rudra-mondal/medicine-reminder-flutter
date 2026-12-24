import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/domain/engine/adherence_engine.dart';
import 'package:medicine_reminder/domain/engine/report_exporter.dart';
import 'package:medicine_reminder/domain/models/day_override.dart';
import 'package:medicine_reminder/domain/models/dose_log.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';

Medicine _altMed({String id = 'm1', String name = 'Thyroid'}) => Medicine(
      id: id,
      name: name,
      dosageLabel: '1 tablet',
      recurrenceType: RecurrenceType.everyNDays,
      intervalDays: 2,
      anchorDate: DateKey(2026, 12, 1),
      startDate: DateKey(2026, 12, 1),
      doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
      createdAtMs: 1000,
      updatedAtMs: 1000,
    );

DoseLog _log(String medId, DateKey d, DoseLogStatus s) => DoseLog(
      id: '${medId}_${d.iso}',
      medicineId: medId,
      scheduledDate: d,
      scheduledTime: TimeOfDayKey(9, 0),
      status: s,
      actionAtMs: d.toLocalDateTime(hour: 9, minute: 5).millisecondsSinceEpoch,
    );

void main() {
  test('zero due doses returns null adherence (never NaN)', () {
    final res = AdherenceEngine.computeRange(
      start: DateKey(2026, 12, 1),
      end: DateKey(2026, 12, 31),
      medicines: const <Medicine>[],
      overrides: const <DayOverride>[],
      logs: const <DoseLog>[],
      now: DateTime(2026, 12, 25, 10, 0),
    );
    expect(res.adherenceRate, isNull);
    expect(res.adherencePercent, isNull);
    expect(res.currentStreak, 0);
    expect(res.bestStreak, 0);
  });

  test('alternating REST days do not break streaks; pending today keeps streak alive', () {
    final med = _altMed();
    // Scheduled TAKE dates: Dec 1, 3, 5, 7, 9, 11 (today Dec 11 pending!)
    final logs = <DoseLog>[
      _log(med.id, DateKey(2026, 12, 1), DoseLogStatus.taken),
      _log(med.id, DateKey(2026, 12, 3), DoseLogStatus.taken),
      _log(med.id, DateKey(2026, 12, 5), DoseLogStatus.taken),
      _log(med.id, DateKey(2026, 12, 7), DoseLogStatus.taken),
      _log(med.id, DateKey(2026, 12, 9), DoseLogStatus.taken),
    ];
    final res = AdherenceEngine.computeRange(
      start: DateKey(2026, 12, 1),
      end: DateKey(2026, 12, 31),
      medicines: <Medicine>[med],
      overrides: const <DayOverride>[],
      logs: logs,
      now: DateTime(2026, 12, 11, 8, 30), // today's dose still upcoming!
    );
    expect(res.takenCount, 5);
    expect(res.missedCount, 0);
    expect(res.adherencePercent, 100);
    expect(res.currentStreak, 5);
    expect(res.bestStreak, 5);
  });

  test('missed dose resets currentStreak while preserving bestStreak; skipped excluded from denom', () {
    final med = _altMed();
    final logs = <DoseLog>[
      _log(med.id, DateKey(2026, 12, 1), DoseLogStatus.taken),
      _log(med.id, DateKey(2026, 12, 3), DoseLogStatus.taken),
      _log(med.id, DateKey(2026, 12, 5), DoseLogStatus.taken),
      // Dec 7 missed!
      _log(med.id, DateKey(2026, 12, 9), DoseLogStatus.skipped),
      _log(med.id, DateKey(2026, 12, 11), DoseLogStatus.taken),
    ];
    final res = AdherenceEngine.computeRange(
      start: DateKey(2026, 12, 1),
      end: DateKey(2026, 12, 12),
      medicines: <Medicine>[med],
      overrides: const <DayOverride>[],
      logs: logs,
      now: DateTime(2026, 12, 12, 10, 0),
    );
    expect(res.takenCount, 4);
    expect(res.missedCount, 1);
    expect(res.skippedCount, 1);
    expect(res.adherencePercent, 80); // 4 / (4 + 1)
    expect(res.bestStreak, 3);
    expect(res.currentStreak, 1);
  });

  test('ReportExporter builds readable text and neutralizes CSV formula injection', () {
    final evilMed = _altMed(id: 'evil', name: '=CMD|calc');
    final txt = ReportExporter.buildPlainText(
      start: DateKey(2026, 12, 1),
      end: DateKey(2026, 12, 3),
      medicines: <Medicine>[evilMed],
      overrides: const <DayOverride>[],
      logs: <DoseLog>[_log('evil', DateKey(2026, 12, 1), DoseLogStatus.taken)],
      now: DateTime(2026, 12, 4, 9, 0),
    );
    expect(txt, contains('MEDICINE REMINDER'));
    expect(txt, contains('Adherence: 50%'));
    expect(txt, contains('TAKEN'));
    expect(txt, contains('MISSED'));

    final csv = ReportExporter.buildCsv(
      start: DateKey(2026, 12, 1),
      end: DateKey(2026, 12, 3),
      medicines: <Medicine>[evilMed],
      overrides: const <DayOverride>[],
      logs: <DoseLog>[_log('evil', DateKey(2026, 12, 1), DoseLogStatus.taken)],
      now: DateTime(2026, 12, 4, 9, 0),
    );
    expect(csv, contains("'=CMD|calc"));
  });
}
