import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_reminder/core/ids/notification_id.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/domain/engine/action_reconciler.dart';
import 'package:medicine_reminder/domain/engine/notification_planner.dart';
import 'package:medicine_reminder/domain/engine/widget_snapshot_builder.dart';
import 'package:medicine_reminder/domain/models/app_settings.dart';
import 'package:medicine_reminder/domain/models/day_override.dart';
import 'package:medicine_reminder/domain/models/dose_log.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';
import 'package:medicine_reminder/domain/models/pending_action.dart';

Medicine _med({
  String id = 'm1',
  RecurrenceType type = RecurrenceType.everyNDays,
  int interval = 2,
  AlertPolicy policy = const AlertPolicy(),
  List<TimeOfDayKey>? times,
}) =>
    Medicine(
      id: id,
      name: 'Pill $id',
      recurrenceType: type,
      intervalDays: interval,
      anchorDate: DateKey(2026, 12, 25),
      startDate: DateKey(2026, 12, 25),
      doseTimes: times ?? <TimeOfDayKey>[TimeOfDayKey(9, 0)],
      alertPolicy: policy,
      createdAtMs: 1000,
      updatedAtMs: 1000,
    );

void main() {
  group('NotificationPlanner', () {
    test('emits zero notifications on rest days and builds exact nag chain on take days', () {
      final med = _med(
        policy: const AlertPolicy(
          notifyStandard: true,
          notifyFullScreen: true,
          notifyPersistent: true,
          notifyAutoNag: true,
          nagIntervalMinutes: 15,
          nagMaxRepeats: 3,
        ),
      );
      final plan = NotificationPlanner.buildPlan(
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 8, 0),
        horizonDays: 5, // Dec 25 (TAKE), 26 (REST), 27 (TAKE), 28 (REST), 29 (TAKE)
      );

      final restTriggers = plan.triggers.where((t) => t.dateIso == '2026-12-26' || t.dateIso == '2026-12-28');
      expect(restTriggers, isEmpty);

      final todayNags = plan.triggers
          .where((t) => t.dateIso == '2026-12-25' && t.role == NotificationRole.nag)
          .toList();
      expect(todayNags.length, 3);
      expect(todayNags[0].triggerAt, DateTime(2026, 12, 25, 9, 15));
      expect(todayNags[2].triggerAt, DateTime(2026, 12, 25, 9, 45));
      expect(plan.midnightRolloverAt, DateTime(2026, 12, 26, 0, 0, 5));
    });

    test('caps primary triggers at maxPrimaryTriggers (120) and skips taken/past doses', () {
      final heavyMeds = List<Medicine>.generate(
        6,
        (i) => _med(
          id: 'h$i',
          type: RecurrenceType.daily,
          times: <TimeOfDayKey>[
            TimeOfDayKey(8, 0),
            TimeOfDayKey(12, 0),
            TimeOfDayKey(18, 0),
          ],
          policy: const AlertPolicy(notifyAutoNag: false),
        ),
      );
      final plan = NotificationPlanner.buildPlan(
        medicines: heavyMeds,
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 10, 0), // 08:00 already past!
        horizonDays: 14,
      );
      final primaryCount = plan.triggers
          .where((t) => t.role == NotificationRole.primary)
          .length;
      expect(primaryCount, lessThanOrEqualTo(NotificationPlanner.maxPrimaryTriggers));
      expect(
        plan.triggers.every((t) => t.triggerAt.isAfter(DateTime(2026, 12, 25, 10, 0))),
        isTrue,
      );
    });
  });

  group('ActionReconciler', () {
    test('is strictly idempotent and enforces timestamp precedence against stale actions', () {
      final med = _med();
      final undoLog = DoseLog(
        id: 'log-1',
        medicineId: med.id,
        scheduledDate: DateKey(2026, 12, 25),
        scheduledTime: TimeOfDayKey(9, 0),
        status: DoseLogStatus.undone,
        actionAtMs: 5000,
      );
      final actions = <PendingNativeAction>[
        PendingNativeAction(
          actionId: 'stale-taken',
          medicineId: med.id,
          scheduledDate: DateKey(2026, 12, 25),
          scheduledTime: TimeOfDayKey(9, 0),
          status: DoseLogStatus.taken,
          timestampMs: 3000, // older than undoLog!
          source: DoseActionSource.widget,
        ),
        PendingNativeAction(
          actionId: 'dup-id',
          medicineId: med.id,
          scheduledDate: DateKey(2026, 12, 25),
          scheduledTime: TimeOfDayKey(9, 0),
          status: DoseLogStatus.taken,
          timestampMs: 6000,
          source: DoseActionSource.notification,
        ),
        PendingNativeAction(
          actionId: 'dup-id', // duplicate in same batch!
          medicineId: med.id,
          scheduledDate: DateKey(2026, 12, 25),
          scheduledTime: TimeOfDayKey(9, 0),
          status: DoseLogStatus.taken,
          timestampMs: 6000,
          source: DoseActionSource.notification,
        ),
        PendingNativeAction(
          actionId: 'unknown-med',
          medicineId: 'does-not-exist',
          scheduledDate: DateKey(2026, 12, 25),
          scheduledTime: TimeOfDayKey(9, 0),
          status: DoseLogStatus.taken,
          timestampMs: 7000,
          source: DoseActionSource.widget,
        ),
        PendingNativeAction(
          actionId: 'future-corrupt',
          medicineId: med.id,
          scheduledDate: DateKey(2026, 12, 25),
          scheduledTime: TimeOfDayKey(9, 0),
          status: DoseLogStatus.taken,
          timestampMs: 10000 + const Duration(days: 5).inMilliseconds,
          source: DoseActionSource.widget,
        ),
      ];

      final res = ActionReconciler.reconcile(
        pendingActions: actions,
        alreadyProcessedIds: const <String>{},
        medicinesById: <String, Medicine>{med.id: med},
        existingLogsByInstanceKey: <String, DoseLog>{undoLog.instanceKey: undoLog},
        nowMs: 10000,
      );

      expect(res.logsToUpsert.length, 1);
      expect(res.logsToUpsert.first.status, DoseLogStatus.taken);
      expect(res.logsToUpsert.first.actionAtMs, 6000);
      expect(res.logsToUpsert.first.clientActionId, 'dup-id');
      expect(res.processedActionIds.toSet(), <String>{
        'stale-taken',
        'dup-id',
        'unknown-med',
        'future-corrupt',
      });
    });
  });

  group('WidgetSnapshotBuilder', () {
    test('builds compact v2 snapshot without tomorrowSummary, honoring Saturday week start and native strings', () {
      final med = _med();
      final jsonStr = WidgetSnapshotBuilder.buildJson(
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        settings: const AppSettings(weekStartDay: WeekStartDay.saturday),
        now: DateTime(2026, 12, 25, 8, 0),
      );
      final map = jsonDecode(jsonStr) as Map<String, Object?>;
      expect(map['schemaVersion'], 3);
      expect(map['localeCode'], 'en');
      expect(map['todayStatus'], 'takeToday');
      expect(map.containsKey('tomorrowSummary'), isFalse);
      expect(map['strings'], isA<Map<Object?, Object?>>());
      final strip = map['weekStrip'] as List<Object?>;
      expect(strip.length, 7);
      expect((strip.first as Map<Object?, Object?>)['dayLabel3'], 'Sat');
      expect((strip.last as Map<Object?, Object?>)['isToday'], isTrue); // Fri
      final dayCache = map['dayCache'] as Map<Object?, Object?>;
      expect(dayCache.containsKey('2026-12-25'), isTrue);
      expect(dayCache.containsKey('2027-01-24'), isTrue); // 30 days ahead cached!
      expect(jsonStr.length, lessThan(32768));
    });

    test('emits native Bangladeshi Bengali strings keeping English digits in v2 snapshot', () {
      final med = _med();
      final jsonStr = WidgetSnapshotBuilder.buildJson(
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        settings: const AppSettings(
          weekStartDay: WeekStartDay.saturday,
          localeCode: 'bn',
        ),
        now: DateTime(2026, 12, 25, 8, 0),
      );
      final map = jsonDecode(jsonStr) as Map<String, Object?>;
      expect(map['localeCode'], 'bn');
      final strings = (map['strings']! as Map<Object?, Object?>);
      expect(strings['takeToday'], 'আজ ওষুধ আছে');
      expect(strings['restDay'], 'আজ বিরতি');
      expect(strings['markTaken'], 'খেয়েছি');
      expect(strings['notifSnoozeFmt'], '{min} মি. পরে');
      expect(strings['alarmPreviewHeader'], 'অ্যালার্ম প্রিভিউ');
      expect(strings['snoozedTitleFmt'], 'আবার মনে করাচ্ছি: {name}');
      expect(strings['restDayRow'], 'আজ কোনো ওষুধ নেই');
      expect(map['todayDisplay'].toString(), contains('25'));
      expect(jsonStr.length, lessThan(32768));
    });

    test('weekStrip emits deduplicated per-medicine dotColors matching Calendar', () {
      final m1 = _med(id: 'm1', times: <TimeOfDayKey>[TimeOfDayKey(9, 0), TimeOfDayKey(21, 0)])
          .copyWith(colorHex: 0xFF0EA5E9);
      final m2 = _med(id: 'm2', times: <TimeOfDayKey>[TimeOfDayKey(15, 0)])
          .copyWith(colorHex: 0xFFF06E53);
      final map = WidgetSnapshotBuilder.buildMap(
        medicines: <Medicine>[m1, m2],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        settings: const AppSettings(weekStartDay: WeekStartDay.saturday),
        now: DateTime(2026, 12, 25, 8, 0), // Fri (take day)
      );
      final strip = map['weekStrip']! as List<Map<String, Object?>>;
      // Fri Dec 25 is take day: m1 has 2 doses (deduped) + m2 has 1 dose -> 2 distinct dots.
      expect(strip.last['dotColors'], <int>[0xFF0EA5E9, 0xFFF06E53]);
      // Thu Dec 24 is rest day (every 2 days anchored on Dec 25) -> empty dotColors.
      expect(strip[5]['dotColors'], isEmpty);
    });
  });
}
