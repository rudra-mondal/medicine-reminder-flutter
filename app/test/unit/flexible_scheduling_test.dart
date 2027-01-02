import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_reminder/core/ids/notification_id.dart';
import 'package:medicine_reminder/core/time/clock.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/data/backup/backup_service.dart';
import 'package:medicine_reminder/data/db/app_database.dart';
import 'package:medicine_reminder/data/repositories/sqlite_medicine_repository.dart';
import 'package:medicine_reminder/domain/engine/notification_planner.dart';
import 'package:medicine_reminder/domain/engine/schedule_engine.dart';
import 'package:medicine_reminder/domain/engine/widget_snapshot_builder.dart';
import 'package:medicine_reminder/domain/models/app_settings.dart';
import 'package:medicine_reminder/domain/models/day_override.dart';
import 'package:medicine_reminder/domain/models/dose_log.dart';
import 'package:medicine_reminder/domain/models/dose_slot.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';
import 'package:medicine_reminder/l10n/app_strings.dart';
import 'package:medicine_reminder/platform/native_bridge.dart';
import 'package:medicine_reminder/platform/notification_service.dart';
import 'package:medicine_reminder/state/app_controller.dart';
import 'package:medicine_reminder/ui/medicines/medicine_editor_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../helpers/in_memory_repository.dart';

void main() {
  sqfliteFfiInit();

  group('Bela defaults & per-slot DoseSlotConfig', () {
    test('Bela defaults are 9 AM (morning), 3 PM (noon), 11 PM (night) with no afternoon', () {
      expect(Bela.morning.defaultAlarmTime, TimeOfDayKey(9, 0));
      expect(Bela.noon.defaultAlarmTime, TimeOfDayKey(15, 0));
      expect(Bela.night.defaultAlarmTime, TimeOfDayKey(23, 0));
    });

    test('1+0+0.5 with separate meals per bela feeds planner and consumes 1.5/day in quantity mode', () {
      final med = Medicine(
        id: 'slot-1',
        name: 'Thyro + Night',
        pillShape: PillShape.tablet,
        unitType: UnitType.tablet,
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 26),
        startDate: DateKey(2026, 12, 26),
        endMode: CourseEndMode.quantity,
        totalQuantity: 4.5,
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0), TimeOfDayKey(23, 0)],
        doseSlots: <DoseSlotConfig>[
          DoseSlotConfig(
            bela: Bela.morning,
            time: TimeOfDayKey(9, 0),
            units: 1.0,
            mealTiming: MealTiming.emptyStomach,
          ),
          DoseSlotConfig(
            bela: Bela.night,
            time: TimeOfDayKey(23, 0),
            units: 0.5,
            mealTiming: MealTiming.afterDinner,
          ),
        ],
        createdAtMs: 1000,
        updatedAtMs: 1000,
      );

      final proj = ScheduleEngine.projectQuantityCourse(
        medicine: med,
        overrides: const <DayOverride>[],
        latestLogByKey: const <String, DoseLog>{},
      );
      // 4.5 units at 1.5/day -> exactly 3 days (Dec 26, 27, 28)!
      expect(proj.plannedDosesCount, 6);
      expect(proj.projectedEndDate, DateKey(2026, 12, 28));

      final plan = NotificationPlanner.buildPlan(
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 26, 7, 0),
        horizonDays: 5,
        localeCode: 'bn',
      );
      final day1 = plan.triggers
          .where((t) => t.dateIso == '2026-12-26' && t.role == NotificationRole.primary)
          .toList();
      expect(day1.length, 2);
      expect(day1.first.body, contains('1 টা'));
      expect(day1.first.body, contains('খালি পেটে'));
      expect(day1.last.body, contains('0.5 টা'));
      expect(day1.last.body, contains('রাতের খাবারের পরে'));
    });

    test('alarm-off bela emits zero notifications and never turns overdue today', () {
      final med = Medicine(
        id: 'no-alarm',
        name: 'Iron',
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 26),
        startDate: DateKey(2026, 12, 26),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        doseSlots: <DoseSlotConfig>[
          DoseSlotConfig(
            bela: Bela.morning,
            time: TimeOfDayKey(9, 0),
            reminderEnabled: false,
            units: 1.0,
          ),
        ],
        createdAtMs: 1000,
        updatedAtMs: 1000,
      );
      final todayLate = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 26),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 26, 23, 30),
      );
      expect(todayLate.doses.single.state, DoseState.upcoming);

      final yesterday = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 26),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 27, 8, 0),
      );
      expect(yesterday.doses.single.state, DoseState.missed);

      final plan = NotificationPlanner.buildPlan(
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 26, 7, 0),
        horizonDays: 5,
      );
      expect(plan.triggers, isEmpty);
    });
  });

  group('DurationDays, CycleOnOff, MonthlyDays & Multi-phase taper', () {
    test('durationDays runs for 14 inclusive calendar days (Dec 26 -> Jan 8)', () {
      final med = Medicine(
        id: 'd14',
        name: 'Antibiotic',
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 26),
        startDate: DateKey(2026, 12, 26),
        endMode: CourseEndMode.durationDays,
        durationDays: 14,
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      expect(med.effectiveStaticEndDate, DateKey(2027, 1, 8));
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2027, 1, 8)), isTrue);
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2027, 1, 9)), isFalse);
    });

    test('cycleOnOff (5 ON / 2 OFF) repeats across year boundary', () {
      final med = Medicine(
        id: 'cyc',
        name: 'Pulse',
        recurrenceType: RecurrenceType.cycleOnOff,
        cycleOnDays: 5,
        cycleOffDays: 2,
        anchorDate: DateKey(2026, 12, 28),
        startDate: DateKey(2026, 12, 28),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      // Dec 28..Jan 1 (5 days ON), Jan 2..3 (2 days OFF), Jan 4 ON
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2026, 12, 28)), isTrue);
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2027, 1, 1)), isTrue);
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2027, 1, 2)), isFalse);
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2027, 1, 3)), isFalse);
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2027, 1, 4)), isTrue);
    });

    test('monthlyDays clamps 31 to Feb 28 (2027), Feb 29 (2028 leap), and Apr 30', () {
      final med = Medicine(
        id: 'mon',
        name: 'VitD Mega',
        recurrenceType: RecurrenceType.monthlyDays,
        monthlyDays: const <int>[15, 31],
        clampMonthEnd: true,
        anchorDate: DateKey(2027, 1, 1),
        startDate: DateKey(2027, 1, 1),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2027, 1, 31)), isTrue);
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2027, 2, 28)), isTrue);
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2027, 4, 30)), isTrue);
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2028, 2, 28)), isFalse);
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2028, 2, 29)), isTrue);
      expect(ScheduleEngine.matchesBaseRecurrence(med, DateKey(2027, 2, 15)), isTrue);
    });

    test('multi-phase taper transitions cleanly across steps and stops after final phase', () {
      final med = Medicine(
        id: 'tap',
        name: 'Eye Drop',
        pillShape: PillShape.drops,
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 26),
        startDate: DateKey(2026, 12, 26),
        phases: <SchedulePhase>[
          SchedulePhase(
            durationDays: 2,
            slots: <DoseSlotConfig>[
              DoseSlotConfig(bela: Bela.morning, time: TimeOfDayKey(9, 0)),
              DoseSlotConfig(bela: Bela.noon, time: TimeOfDayKey(15, 0)),
              DoseSlotConfig(bela: Bela.night, time: TimeOfDayKey(23, 0)),
            ],
          ),
          SchedulePhase(
            durationDays: 2,
            slots: <DoseSlotConfig>[
              DoseSlotConfig(bela: Bela.morning, time: TimeOfDayKey(9, 0)),
              DoseSlotConfig(bela: Bela.night, time: TimeOfDayKey(23, 0)),
            ],
          ),
        ],
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      final day1 = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 26),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 26, 8, 0),
      );
      final day3 = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 28),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 26, 8, 0),
      );
      final day5 = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 30),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 26, 8, 0),
      );
      expect(day1.doses.length, 3);
      expect(day1.doses.first.phaseIndex, 0);
      expect(day1.doses.first.phaseCount, 2);
      expect(day3.doses.length, 2);
      expect(day3.doses.first.phaseIndex, 1);
      expect(day5.doses, isEmpty);
    });
  });

  group('Orthogonal stock tracker, SQLite v2->v3 rebuild migration & .medr v4', () {
    test('stock decrements on taken, restores on undo, warns low WITHOUT stopping reminders', () async {
      final repo = InMemoryMedicineRepository();
      final med = Medicine(
        id: 'stk',
        name: 'BP Tablet',
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 26),
        startDate: DateKey(2026, 12, 26),
        stockOnHand: 2.0,
        stockLowThreshold: 1.5,
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        doseSlots: <DoseSlotConfig>[
          DoseSlotConfig(bela: Bela.morning, time: TimeOfDayKey(9, 0), units: 1.0),
        ],
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      await repo.upsertMedicine(med);
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 26, 9, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      await ctrl.initialize();

      await ctrl.logDoseAction(
        medicine: med,
        date: ctrl.today,
        time: TimeOfDayKey(9, 0),
        status: DoseLogStatus.taken,
        source: DoseActionSource.app,
      );
      final afterTake = ctrl.activeMedicines.single;
      expect(afterTake.stockOnHand, 1.0);
      expect(afterTake.isLowStock, isTrue);
      // Reminders continue even when stock is low!
      expect(
        ScheduleEngine.matchesBaseRecurrence(afterTake, DateKey(2026, 12, 27)),
        isTrue,
      );

      await ctrl.undoDose(
        medicine: afterTake,
        date: ctrl.today,
        time: TimeOfDayKey(9, 0),
      );
      expect(ctrl.activeMedicines.single.stockOnHand, 2.0);
      expect(ctrl.activeMedicines.single.isLowStock, isFalse);

      await ctrl.restockMedicine(ctrl.activeMedicines.single, 30);
      expect(ctrl.activeMedicines.single.stockOnHand, 32.0);
    });

    test('SQLite v2->v3 rebuild migration preserves ALL dose_logs and day_overrides (zero cascade delete)', () async {
      final dir = await Directory.systemTemp.createTemp('mr_v3_mig_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final dbPath = '${dir.path}/v2.db';
      databaseFactory = databaseFactoryFfi;

      final v2 = await openDatabase(
        dbPath,
        version: 2,
        onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON;'),
        onCreate: (db, _) async {
          await db.execute('''
CREATE TABLE medicines (
  id TEXT PRIMARY KEY NOT NULL,
  name TEXT NOT NULL,
  dosage_label TEXT NOT NULL DEFAULT '',
  meal_timing TEXT NOT NULL DEFAULT 'anytime',
  meal_timing_custom TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '',
  pill_shape TEXT NOT NULL DEFAULT 'capsule',
  color_hex INTEGER NOT NULL,
  photo_rel_path TEXT,
  recurrence_type TEXT NOT NULL CHECK (recurrence_type IN ('daily','everyNDays','specificWeekdays')),
  interval_days INTEGER NOT NULL DEFAULT 2 CHECK (interval_days BETWEEN 1 AND 365),
  weekdays_mask INTEGER NOT NULL DEFAULT 0 CHECK (weekdays_mask BETWEEN 0 AND 127),
  anchor_date TEXT NOT NULL,
  start_date TEXT NOT NULL,
  end_date TEXT CHECK (end_date IS NULL OR end_date >= start_date),
  end_mode TEXT NOT NULL DEFAULT 'never' CHECK (end_mode IN ('never','date','quantity')),
  total_quantity REAL CHECK (total_quantity IS NULL OR total_quantity > 0),
  units_per_dose REAL NOT NULL DEFAULT 1.0 CHECK (units_per_dose > 0),
  is_paused INTEGER NOT NULL DEFAULT 0 CHECK (is_paused IN (0,1)),
  paused_from TEXT,
  dose_times_json TEXT NOT NULL,
  notify_standard INTEGER NOT NULL DEFAULT 1 CHECK (notify_standard IN (0,1)),
  notify_full_screen INTEGER NOT NULL DEFAULT 0 CHECK (notify_full_screen IN (0,1)),
  notify_persistent INTEGER NOT NULL DEFAULT 0 CHECK (notify_persistent IN (0,1)),
  notify_auto_nag INTEGER NOT NULL DEFAULT 1 CHECK (notify_auto_nag IN (0,1)),
  nag_interval_minutes INTEGER NOT NULL DEFAULT 15 CHECK (nag_interval_minutes BETWEEN 5 AND 120),
  nag_max_repeats INTEGER NOT NULL DEFAULT 6 CHECK (nag_max_repeats BETWEEN 0 AND 12),
  snooze_minutes INTEGER NOT NULL DEFAULT 15 CHECK (snooze_minutes BETWEEN 5 AND 120),
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER
);
''');
          await db.execute('''
CREATE TABLE day_overrides (
  id TEXT PRIMARY KEY NOT NULL,
  medicine_id TEXT NOT NULL,
  override_date TEXT NOT NULL,
  time_key TEXT,
  override_type TEXT NOT NULL,
  paired_override_id TEXT,
  linked_date TEXT,
  units_amount REAL,
  note TEXT NOT NULL DEFAULT '',
  created_at_ms INTEGER NOT NULL,
  FOREIGN KEY (medicine_id) REFERENCES medicines(id) ON DELETE CASCADE
);
''');
          await db.execute('''
CREATE TABLE dose_logs (
  id TEXT PRIMARY KEY NOT NULL,
  medicine_id TEXT NOT NULL,
  scheduled_date TEXT NOT NULL,
  scheduled_time TEXT NOT NULL,
  status TEXT NOT NULL,
  action_at_ms INTEGER NOT NULL,
  snooze_until_ms INTEGER,
  source TEXT NOT NULL,
  client_action_id TEXT UNIQUE,
  revision INTEGER NOT NULL DEFAULT 1,
  note TEXT NOT NULL DEFAULT '',
  UNIQUE (medicine_id, scheduled_date, scheduled_time),
  FOREIGN KEY (medicine_id) REFERENCES medicines(id) ON DELETE CASCADE
);
''');
          await db.execute('''
CREATE TABLE app_settings (
  key TEXT PRIMARY KEY NOT NULL,
  value_json TEXT NOT NULL
);
''');
          await db.execute('''
CREATE TABLE processed_native_actions (
  action_id TEXT PRIMARY KEY NOT NULL,
  processed_at_ms INTEGER NOT NULL
);
''');
          await db.insert('medicines', <String, Object?>{
            'id': 'm-keep',
            'name': 'KeepMe',
            'color_hex': 0xFF1F3F6B,
            'recurrence_type': 'daily',
            'anchor_date': '2026-12-01',
            'start_date': '2026-12-01',
            'end_mode': 'never',
            'dose_times_json': '["09:00"]',
            'created_at_ms': 100,
            'updated_at_ms': 100,
          });
          await db.insert('day_overrides', <String, Object?>{
            'id': 'ov-keep',
            'medicine_id': 'm-keep',
            'override_date': '2026-12-20',
            'override_type': 'skipDay',
            'created_at_ms': 100,
          });
          await db.insert('dose_logs', <String, Object?>{
            'id': 'log-keep',
            'medicine_id': 'm-keep',
            'scheduled_date': '2026-12-19',
            'scheduled_time': '09:00',
            'status': 'taken',
            'action_at_ms': 200,
            'source': 'app',
          });
        },
      );
      await v2.close();

      final v3 = await AppDatabase.openAtPath(dbPath);
      addTearDown(v3.close);
      final repo = SqliteMedicineRepository(v3);
      expect((await repo.getMedicineById('m-keep'))?.name, 'KeepMe');
      expect((await repo.getAllOverrides()).length, 1);
      expect((await repo.getAllLogs()).length, 1);
      final fkRows = await v3.rawQuery('PRAGMA foreign_keys;');
      expect(fkRows.first.values.first, 1);
      expect(await v3.rawQuery('PRAGMA foreign_key_check;'), isEmpty);

      // New v3 CHECK constraints accept cycleOnOff, monthlyDays & durationDays cleanly.
      final newMed = Medicine(
        id: 'm-cyc',
        name: 'CycleMed',
        unitType: UnitType.drops,
        pillShape: PillShape.drops,
        recurrenceType: RecurrenceType.cycleOnOff,
        cycleOnDays: 21,
        cycleOffDays: 7,
        anchorDate: DateKey(2026, 12, 26),
        startDate: DateKey(2026, 12, 26),
        endMode: CourseEndMode.durationDays,
        durationDays: 56,
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        doseSlots: <DoseSlotConfig>[
          DoseSlotConfig(
            bela: Bela.morning,
            time: TimeOfDayKey(9, 0),
            units: 2,
            instruction: 'Left eye',
          ),
        ],
        stockOnHand: 20,
        stockLowThreshold: 5,
        prescribedBy: 'Eye Dr',
        conditionTag: 'Cataract',
        createdAtMs: 500,
        updatedAtMs: 500,
      );
      await repo.upsertMedicine(newMed);
      final back = await repo.getMedicineById('m-cyc');
      expect(back!.effectiveUnitType, UnitType.drops);
      expect(back.cycleOnDays, 21);
      expect(back.durationDays, 56);
      expect(back.effectiveSlots.single.instruction, 'Left eye');
      expect(back.prescribedBy, 'Eye Dr');

      final svc = BackupService(repository: repo);
      final (bytes, env) = await svc.createMedrArchive(exportedAtMs: 900);
      expect(env.schemaVersion, 4);
      final parsed = svc.parseAndVerifyMedr(filename: 'v4.medr', archiveBytes: bytes);
      expect(parsed.isOk, isTrue);
      final imported = parsed.valueOrNull!.payload.medicines.firstWhere((m) => m.id == 'm-cyc');
      expect(imported.effectiveSlots.single.units, 2.0);
      expect(imported.stockOnHand, 20.0);
    });
  });

  group('Guided 5-step MedicineEditorScreen journey (no presets, no বিকাল)', () {
    testWidgets('walks all 5 Bengali steps on 360x806 with zero overflow', (tester) async {
      tester.view.physicalSize = const Size(360, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = InMemoryMedicineRepository();
      await repo.saveSettings(const AppSettings(localeCode: 'bn'));
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 26, 9, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      await ctrl.initialize();

      await tester.pumpWidget(
        MaterialApp(home: MedicineEditorScreen(controller: ctrl, isNew: true)),
      );
      await tester.pumpAndSettle();

      // Step 1: Type & Name (no presets!)
      expect(find.textContaining('ধাপ 1/5'), findsOneWidget);
      expect(find.textContaining('1+0+1'), findsNothing);
      await tester.enterText(find.byType(TextField).first, 'ক্যালসিয়াম');
      await tester.tap(find.text('পরের ধাপ'));
      await tester.pumpAndSettle();

      // Step 2: Days & Duration (now hosts the live 14-day preview strip!)
      expect(find.textContaining('ধাপ 2/5'), findsOneWidget);
      expect(find.text('কয় দিন'), findsOneWidget);
      expect(find.text('মোট সংখ্যা'), findsOneWidget);
      expect(find.textContaining('আগামী 14 দিনের তালিকা'), findsOneWidget);
      await tester.tap(find.text('দিন পর পর'));
      await tester.pumpAndSettle();
      expect(find.text('1 দিন পর পর'), findsWidgets);
      await tester.tap(find.text('পরের ধাপ'));
      await tester.pumpAndSettle();

      // Step 3: Bela (ONLY সকাল, দুপুর, রাত — NO বিকাল!)
      expect(find.textContaining('ধাপ 3/5'), findsOneWidget);
      expect(find.text('সকাল'), findsOneWidget);
      expect(find.text('দুপুর'), findsOneWidget);
      expect(find.text('রাত'), findsOneWidget);
      expect(find.text('বিকাল'), findsNothing);
      await tester.tap(find.text('রাত'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('পরের ধাপ'));
      await tester.pumpAndSettle();

      // Step 4: How to Take (single vs separate per bela!)
      expect(find.textContaining('ধাপ 4/5'), findsOneWidget);
      expect(find.text('সব বেলায় একই'), findsOneWidget);
      expect(find.text('আলাদা নিয়ম'), findsOneWidget);
      // Shared multi-bela mode shows neutral options + ঘুমানোর আগে, zero cross-bela meal names.
      expect(find.text('খাবারের আগে'), findsOneWidget);
      expect(find.text('খাবারের পরে'), findsOneWidget);
      expect(find.text('ঘুমানোর আগে'), findsOneWidget);
      expect(find.text('সকালের নাস্তার আগে'), findsNothing);
      expect(find.text('সকালের নাস্তার পরে'), findsNothing);
      expect(find.text('দুপুরের খাবারের আগে'), findsNothing);
      expect(find.text('দুপুরের খাবারের পরে'), findsNothing);
      expect(find.text('রাতের খাবারের আগে'), findsNothing);
      expect(find.text('রাতের খাবারের পরে'), findsNothing);
      await tester.tap(find.text('পরের ধাপ'));
      await tester.pumpAndSettle();

      // Step 5: Optional Alarm defaults (9:00 AM & 11:00 PM) + More options (14-day preview moved to Step 2)
      expect(find.textContaining('ধাপ 5/5'), findsOneWidget);
      expect(find.textContaining('9:00 AM'), findsWidgets);
      expect(find.textContaining('11:00 PM'), findsWidgets);
      expect(find.textContaining('আরও অপশন'), findsOneWidget);
      expect(find.textContaining('আগামী 14 দিনের তালিকা'), findsNothing);

      // Verify compact Bengali widget headline & unambiguous short weekdays
      expect(AppL10n.bn.nativeWidgetStrings()['takeToday'], 'আজ ওষুধ আছে');
      expect(AppL10n.bn.weekdayCompact2(DateTime.saturday), 'শনি');
      expect(AppL10n.bn.weekdayCompact2(DateTime.sunday), 'রবি');
      expect(AppL10n.bn.weekdayCompact2(DateTime.monday), 'সোম');
      expect(AppL10n.bn.weekdayCompact2(DateTime.tuesday), 'মঙ্গ');
      expect(AppL10n.bn.weekdayCompact2(DateTime.wednesday), 'বুধ');
      expect(AppL10n.bn.weekdayCompact2(DateTime.thursday), 'বৃহ');
      expect(AppL10n.bn.weekdayCompact2(DateTime.friday), 'শুক্র');
    });

    test('MealTiming helpers & auto-adaptation isolate belas across planner and widgets', () {
      expect(
        MealTiming.sharedOptions,
        const <MealTiming>[
          MealTiming.anytime,
          MealTiming.emptyStomach,
          MealTiming.beforeMeal,
          MealTiming.afterMeal,
          MealTiming.beforeBed,
          MealTiming.custom,
        ],
      );
      expect(
        MealTiming.optionsForBela(Bela.morning),
        isNot(anyOf(contains(MealTiming.beforeLunch), contains(MealTiming.afterDinner), contains(MealTiming.beforeBed))),
      );
      expect(
        MealTiming.optionsForBela(Bela.noon),
        isNot(anyOf(contains(MealTiming.beforeBreakfast), contains(MealTiming.afterDinner), contains(MealTiming.beforeBed))),
      );
      expect(
        MealTiming.optionsForBela(Bela.night),
        containsAll(<MealTiming>[MealTiming.beforeDinner, MealTiming.afterDinner, MealTiming.beforeBed]),
      );
      expect(
        MealTiming.optionsForBela(Bela.night),
        isNot(anyOf(contains(MealTiming.beforeBreakfast), contains(MealTiming.afterLunch))),
      );

      expect(AppL10n.bn.mealLabel(MealTiming.afterMeal, bela: Bela.morning), 'সকালের নাস্তার পরে');
      expect(AppL10n.bn.mealLabel(MealTiming.afterMeal, bela: Bela.noon), 'দুপুরের খাবারের পরে');
      expect(AppL10n.bn.mealLabel(MealTiming.afterMeal, bela: Bela.night), 'রাতের খাবারের পরে');
      expect(AppL10n.en.mealLabel(MealTiming.beforeMeal, bela: Bela.morning), 'Before breakfast');
      expect(AppL10n.en.mealLabel(MealTiming.beforeMeal, bela: Bela.night), 'Before dinner');
      expect(AppL10n.bn.mealLabel(MealTiming.beforeBed, bela: Bela.morning), 'ঘুমানোর আগে');

      expect(MealTiming.afterBreakfast.neutralize(), MealTiming.afterMeal);
      expect(MealTiming.beforeLunch.neutralize(), MealTiming.beforeMeal);
      expect(MealTiming.beforeBed.coerceForBela(Bela.morning), MealTiming.anytime);
      expect(MealTiming.afterLunch.coerceForBela(Bela.night), MealTiming.afterDinner);

      final med = Medicine(
        id: 'neutral-adapt',
        name: 'Zinc',
        pillShape: PillShape.tablet,
        unitType: UnitType.tablet,
        mealTiming: MealTiming.afterMeal,
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 26),
        startDate: DateKey(2026, 12, 26),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0), TimeOfDayKey(23, 0)],
        doseSlots: <DoseSlotConfig>[
          DoseSlotConfig(bela: Bela.morning, time: TimeOfDayKey(9, 0), mealTiming: MealTiming.afterMeal),
          DoseSlotConfig(bela: Bela.night, time: TimeOfDayKey(23, 0), mealTiming: MealTiming.afterMeal),
        ],
        createdAtMs: 1000,
        updatedAtMs: 1000,
      );
      final plan = NotificationPlanner.buildPlan(
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 26, 7, 0),
        horizonDays: 2,
        localeCode: 'bn',
      );
      final day1 = plan.triggers
          .where((t) => t.dateIso == '2026-12-26' && t.role == NotificationRole.primary)
          .toList();
      expect(day1.first.mealLabel, 'সকালের নাস্তার পরে');
      expect(day1.last.mealLabel, 'রাতের খাবারের পরে');

      final snap = WidgetSnapshotBuilder.buildMap(
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        settings: const AppSettings(localeCode: 'bn'),
        now: DateTime(2026, 12, 26, 7, 0),
      );
      final doses = snap['todayDoses']! as List<Map<String, Object?>>;
      expect(doses.first['mealLabel'], 'সকালের নাস্তার পরে');
      expect(doses.last['mealLabel'], 'রাতের খাবারের পরে');
    });

    testWidgets('Step 4 filters meal options dynamically for 1 bela, shared multi-bela, and per-bela cards', (tester) async {
      tester.view.physicalSize = const Size(360, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = InMemoryMedicineRepository();
      await repo.saveSettings(const AppSettings(localeCode: 'bn'));
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 26, 9, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      await ctrl.initialize();

      await tester.pumpWidget(
        MaterialApp(home: MedicineEditorScreen(controller: ctrl, isNew: true)),
      );
      await tester.pumpAndSettle();

      // Step 1 -> Step 2 -> Step 3 (only সকাল selected by default)
      await tester.enterText(find.byType(TextField).first, 'ভিটামিন');
      await tester.tap(find.text('পরের ধাপ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('পরের ধাপ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('পরের ধাপ'));
      await tester.pumpAndSettle();

      // Single bela (সকাল only): shows morning-specific options, hides noon/night/neutral/beforeBed.
      expect(find.text('সকালের নাস্তার আগে'), findsOneWidget);
      expect(find.text('সকালের নাস্তার পরে'), findsOneWidget);
      expect(find.text('খাবারের আগে'), findsNothing);
      expect(find.text('খাবারের পরে'), findsNothing);
      expect(find.text('দুপুরের খাবারের আগে'), findsNothing);
      expect(find.text('রাতের খাবারের পরে'), findsNothing);
      expect(find.text('ঘুমানোর আগে'), findsNothing);

      // Go back to Step 3, also select রাত -> Step 4 (shared mode)
      await tester.tap(find.text('পিছনে'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('রাত'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('পরের ধাপ'));
      await tester.pumpAndSettle();

      // Switch to আলাদা নিয়ম (Per bela) and check each card strictly contains only its own meal options.
      await tester.tap(find.text('আলাদা নিয়ম'));
      await tester.pumpAndSettle();

      final morningHeader = find.textContaining('সকাল •');
      final nightHeader = find.textContaining('রাত •');
      expect(morningHeader, findsOneWidget);
      expect(nightHeader, findsOneWidget);

      final morningCard = find.ancestor(of: morningHeader, matching: find.byType(Material)).first;
      final nightCard = find.ancestor(of: nightHeader, matching: find.byType(Material)).first;

      expect(find.descendant(of: morningCard, matching: find.text('সকালের নাস্তার পরে')), findsOneWidget);
      expect(find.descendant(of: morningCard, matching: find.text('দুপুরের খাবারের আগে')), findsNothing);
      expect(find.descendant(of: morningCard, matching: find.text('রাতের খাবারের পরে')), findsNothing);
      expect(find.descendant(of: morningCard, matching: find.text('ঘুমানোর আগে')), findsNothing);

      expect(find.descendant(of: nightCard, matching: find.text('রাতের খাবারের পরে')), findsOneWidget);
      expect(find.descendant(of: nightCard, matching: find.text('ঘুমানোর আগে')), findsOneWidget);
      expect(find.descendant(of: nightCard, matching: find.text('সকালের নাস্তার পরে')), findsNothing);
      expect(find.descendant(of: nightCard, matching: find.text('দুপুরের খাবারের আগে')), findsNothing);
    });
  });
}
