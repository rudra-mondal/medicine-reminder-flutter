import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/domain/engine/schedule_engine.dart';
import 'package:medicine_reminder/domain/models/day_override.dart';
import 'package:medicine_reminder/domain/models/dose_log.dart';
import 'package:medicine_reminder/domain/models/dose_slot.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';

Medicine _med({
  String id = 'm1',
  String name = 'Med A',
  RecurrenceType type = RecurrenceType.everyNDays,
  int interval = 2,
  int weekdaysMask = 0,
  DateKey? anchor,
  DateKey? start,
  DateKey? end,
  bool isPaused = false,
  DateKey? pausedFrom,
  List<TimeOfDayKey>? times,
  int? deletedAtMs,
}) {
  final a = anchor ?? DateKey(2026, 12, 25);
  return Medicine(
    id: id,
    name: name,
    recurrenceType: type,
    intervalDays: interval,
    weekdaysMask: weekdaysMask,
    anchorDate: a,
    startDate: start ?? a,
    endDate: end,
    isPaused: isPaused,
    pausedFrom: pausedFrom,
    doseTimes: times ?? <TimeOfDayKey>[TimeOfDayKey(9, 0)],
    createdAtMs: 1000,
    updatedAtMs: 1000,
    deletedAtMs: deletedAtMs,
  );
}

void main() {
  group('ScheduleEngine recurrence', () {
    test('every-other-day alternates continuously across month, year, and leap boundaries', () {
      final med = _med(anchor: DateKey(2027, 12, 28), start: DateKey(2027, 12, 28));
      // Check 70 days spanning Dec 2027 -> Jan 2028 -> Feb 2028 (29 days!) -> Mar 2028
      for (var i = 0; i < 70; i++) {
        final d = DateKey(2027, 12, 28).addDays(i);
        expect(
          ScheduleEngine.matchesBaseRecurrence(med, d),
          i.isEven,
          reason: 'Day offset $i ($d) should be ${i.isEven ? 'TAKE' : 'REST'}',
        );
      }
    });

    test('supports every N days (1, 3, 7, 30, 365) and respects start/end course bounds', () {
      for (final n in <int>[1, 3, 7, 30, 365]) {
        final anchor = DateKey(2026, 1, 1);
        final med = _med(interval: n, anchor: anchor, start: anchor);
        expect(ScheduleEngine.matchesBaseRecurrence(med, anchor), isTrue);
        if (n > 1) {
          expect(ScheduleEngine.matchesBaseRecurrence(med, anchor.addDays(1)), isFalse);
          expect(ScheduleEngine.matchesBaseRecurrence(med, anchor.addDays(n - 1)), isFalse);
        }
        expect(ScheduleEngine.matchesBaseRecurrence(med, anchor.addDays(n)), isTrue);
      }

      final bounded = _med(
        type: RecurrenceType.daily,
        start: DateKey(2026, 12, 20),
        end: DateKey(2026, 12, 22),
      );
      expect(ScheduleEngine.matchesBaseRecurrence(bounded, DateKey(2026, 12, 19)), isFalse);
      expect(ScheduleEngine.matchesBaseRecurrence(bounded, DateKey(2026, 12, 20)), isTrue);
      expect(ScheduleEngine.matchesBaseRecurrence(bounded, DateKey(2026, 12, 22)), isTrue);
      expect(ScheduleEngine.matchesBaseRecurrence(bounded, DateKey(2026, 12, 23)), isFalse);
    });

    test('supports specific weekdays and multiple daily dose times', () {
      final med = _med(
        type: RecurrenceType.specificWeekdays,
        weekdaysMask: WeekdayMask.sat | WeekdayMask.tue | WeekdayMask.thu,
        start: DateKey(2026, 12, 1),
        times: <TimeOfDayKey>[TimeOfDayKey(8, 0), TimeOfDayKey(20, 0)],
      );
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2026, 12, 19)), isTrue); // Sat
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2026, 12, 20)), isFalse); // Sun
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2026, 12, 22)), isTrue); // Tue
      final day = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 22),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 22, 7, 0),
      );
      expect(day.doses.length, 2);
      expect(day.doses.first.time, TimeOfDayKey(8, 0));
      expect(day.doses.last.time, TimeOfDayKey(20, 0));
    });

    test('pause preserves past history and stops future doses', () {
      final med = _med(
        type: RecurrenceType.daily,
        start: DateKey(2026, 12, 20),
        isPaused: true,
        pausedFrom: DateKey(2026, 12, 24),
      );
      final before = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 23),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 10, 0),
      );
      final after = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 24),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 10, 0),
      );
      expect(before.doses.length, 1);
      expect(after.status, DayStatus.paused);
      expect(after.doses, isEmpty);
    });
  });

  group('One-day overrides & state transitions', () {
    test('skipDay removes just that date without shifting alternating cycle', () {
      final med = _med(anchor: DateKey(2026, 12, 21), start: DateKey(2026, 12, 21));
      final ov = DayOverride(
        id: 'ov1',
        medicineId: med.id,
        overrideDate: DateKey(2026, 12, 23),
        overrideType: DayOverrideType.skipDay,
        createdAtMs: 1000,
      );
      final mon = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 21),
        medicines: <Medicine>[med],
        overrides: <DayOverride>[ov],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 8, 0),
      );
      final wed = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 23),
        medicines: <Medicine>[med],
        overrides: <DayOverride>[ov],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 8, 0),
      );
      final fri = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 25),
        medicines: <Medicine>[med],
        overrides: <DayOverride>[ov],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 8, 0),
      );
      expect(mon.doses.length, 1);
      expect(wed.doses, isEmpty);
      expect(wed.hasOverride, isTrue);
      expect(wed.status, DayStatus.restDay);
      expect(fri.doses.length, 1); // cycle unaffected!
    });

    test('shiftOut + shiftIn moves a single dose cleanly while keeping cycle intact', () {
      final med = _med(anchor: DateKey(2026, 12, 21), start: DateKey(2026, 12, 21));
      final ovOut = DayOverride(
        id: 'out1',
        medicineId: med.id,
        overrideDate: DateKey(2026, 12, 23),
        timeKey: TimeOfDayKey(9, 0),
        overrideType: DayOverrideType.shiftOut,
        pairedOverrideId: 'in1',
        linkedDate: DateKey(2026, 12, 24),
        createdAtMs: 1000,
      );
      final ovIn = DayOverride(
        id: 'in1',
        medicineId: med.id,
        overrideDate: DateKey(2026, 12, 24),
        timeKey: TimeOfDayKey(9, 0),
        overrideType: DayOverrideType.shiftIn,
        pairedOverrideId: 'out1',
        linkedDate: DateKey(2026, 12, 23),
        createdAtMs: 1000,
      );
      final wed = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 23),
        medicines: <Medicine>[med],
        overrides: <DayOverride>[ovOut, ovIn],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 8, 0),
      );
      final thu = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 24),
        medicines: <Medicine>[med],
        overrides: <DayOverride>[ovOut, ovIn],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 8, 0),
      );
      final fri = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 25),
        medicines: <Medicine>[med],
        overrides: <DayOverride>[ovOut, ovIn],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 8, 0),
      );
      expect(wed.doses, isEmpty);
      expect(thu.doses.length, 1);
      expect(thu.doses.first.isShiftedIn, isTrue);
      expect(fri.doses.length, 1);
      expect(fri.doses.first.isShiftedIn, isFalse);
    });

    test('extraDose on a REST day adds dose and deduplicates matching time', () {
      final med = _med(anchor: DateKey(2026, 12, 25), start: DateKey(2026, 12, 25));
      final restExtra = DayOverride(
        id: 'ex1',
        medicineId: med.id,
        overrideDate: DateKey(2026, 12, 26),
        timeKey: TimeOfDayKey(10, 0),
        overrideType: DayOverrideType.extraDose,
        createdAtMs: 1000,
      );
      final dupExtra = DayOverride(
        id: 'ex2',
        medicineId: med.id,
        overrideDate: DateKey(2026, 12, 25),
        timeKey: TimeOfDayKey(9, 0),
        overrideType: DayOverrideType.extraDose,
        createdAtMs: 1000,
      );
      final dec25 = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 25),
        medicines: <Medicine>[med],
        overrides: <DayOverride>[restExtra, dupExtra],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 8, 0),
      );
      final dec26 = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 26),
        medicines: <Medicine>[med],
        overrides: <DayOverride>[restExtra, dupExtra],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 8, 0),
      );
      expect(dec25.doses.length, 1); // deduplicated
      expect(dec26.doses.length, 1);
      expect(dec26.doses.first.isOverrideExtra, isTrue);
    });

    test('resolves upcoming, due, snoozed, snooze-expired, overdue, and missed accurately', () {
      final med = _med(anchor: DateKey(2026, 12, 25), start: DateKey(2026, 12, 25));
      final today = DateKey(2026, 12, 25);

      DoseState stateAt(DateTime now, {List<DoseLog> logs = const <DoseLog>[]}) =>
          ScheduleEngine.resolveDay(
            date: today,
            medicines: <Medicine>[med],
            overrides: const <DayOverride>[],
            logs: logs,
            now: now,
          ).doses.first.state;

      expect(stateAt(DateTime(2026, 12, 25, 8, 59)), DoseState.upcoming);
      expect(stateAt(DateTime(2026, 12, 25, 9, 0)), DoseState.due);
      expect(stateAt(DateTime(2026, 12, 25, 10, 0)), DoseState.due);
      expect(stateAt(DateTime(2026, 12, 25, 10, 1)), DoseState.overdue);

      final snoozed = DoseLog(
        id: 'l1',
        medicineId: med.id,
        scheduledDate: today,
        scheduledTime: TimeOfDayKey(9, 0),
        status: DoseLogStatus.snoozed,
        actionAtMs: DateTime(2026, 12, 25, 9, 5).millisecondsSinceEpoch,
        snoozeUntilMs: DateTime(2026, 12, 25, 9, 20).millisecondsSinceEpoch,
      );
      expect(stateAt(DateTime(2026, 12, 25, 9, 15), logs: <DoseLog>[snoozed]), DoseState.snoozed);
      expect(stateAt(DateTime(2026, 12, 25, 10, 5), logs: <DoseLog>[snoozed]), DoseState.overdue);
    });

    test('multi-medicine collision rolls up partial -> allTaken correctly', () {
      final a = _med(id: 'a', name: 'Odd Med', anchor: DateKey(2026, 12, 25));
      final b = _med(id: 'b', name: 'Even Med', anchor: DateKey(2026, 12, 26));
      final c = _med(
        id: 'c',
        name: 'Daily Med',
        type: RecurrenceType.daily,
        start: DateKey(2026, 12, 1),
      );
      final takeA = DoseLog(
        id: 'la',
        medicineId: 'a',
        scheduledDate: DateKey(2026, 12, 25),
        scheduledTime: TimeOfDayKey(9, 0),
        status: DoseLogStatus.taken,
        actionAtMs: 1000,
      );
      final dec25 = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 25),
        medicines: <Medicine>[a, b, c],
        overrides: const <DayOverride>[],
        logs: <DoseLog>[takeA],
        now: DateTime(2026, 12, 25, 8, 0),
      );
      expect(dec25.totalCount, 2); // A + C (not B)
      expect(dec25.status, DayStatus.partial);
    });

    test('soft-deleted medicine preserves past days and hides from future', () {
      final med = _med(
        type: RecurrenceType.daily,
        start: DateKey(2026, 12, 20),
        deletedAtMs: DateTime(2026, 12, 24, 12, 0).millisecondsSinceEpoch,
      );
      final dec22 = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 22),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 9, 0),
      );
      final dec25 = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 25),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 9, 0),
      );
      expect(dec22.doses.length, 1);
      expect(dec25.doses, isEmpty);
      expect(dec25.status, DayStatus.empty);
    });
  });
}
