import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_reminder/core/time/clock.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/data/backup/backup_service.dart';
import 'package:medicine_reminder/data/db/app_database.dart';
import 'package:medicine_reminder/data/repositories/sqlite_medicine_repository.dart';
import 'package:medicine_reminder/domain/engine/notification_planner.dart';
import 'package:medicine_reminder/domain/engine/schedule_engine.dart';
import 'package:medicine_reminder/domain/models/app_settings.dart';
import 'package:medicine_reminder/domain/models/day_override.dart';
import 'package:medicine_reminder/domain/models/dose_log.dart';
import 'package:medicine_reminder/domain/models/dose_slot.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';
import 'package:medicine_reminder/platform/native_bridge.dart';
import 'package:medicine_reminder/platform/notification_service.dart';
import 'package:medicine_reminder/state/app_controller.dart';
import 'package:medicine_reminder/ui/calendar/day_detail_sheet.dart';
import 'package:medicine_reminder/ui/medicines/medicine_editor_screen.dart';
import 'package:medicine_reminder/ui/medicines/medicines_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../helpers/in_memory_repository.dart';

Medicine _qtyMed({
  String id = 'q1',
  String name = 'Antibiotic',
  double total = 10,
  double perDose = 1,
  int interval = 2,
  DateKey? start,
  List<TimeOfDayKey>? times,
}) {
  final s = start ?? DateKey(2026, 12, 26);
  return Medicine(
    id: id,
    name: name,
    dosageLabel: '${formatUnitAmount(perDose)} tablet',
    recurrenceType: RecurrenceType.everyNDays,
    intervalDays: interval,
    anchorDate: s,
    startDate: s,
    endMode: CourseEndMode.quantity,
    totalQuantity: total,
    unitsPerDose: perDose,
    doseTimes: times ?? <TimeOfDayKey>[TimeOfDayKey(9, 0)],
    createdAtMs: 1000,
    updatedAtMs: 1000,
  );
}

void main() {
  sqfliteFfiInit();

  group('Dynamic quantity-based course end-date engine', () {
    test('alternating 1 দিন পর পর with 10 tablets ends on Jan 13 and stops afterward', () {
      final med = _qtyMed();
      final proj = ScheduleEngine.projectQuantityCourse(
        medicine: med,
        overrides: const <DayOverride>[],
        latestLogByKey: const <String, DoseLog>{},
      );
      expect(proj.plannedDosesCount, 10);
      expect(proj.projectedEndDate, DateKey(2027, 1, 13));
      expect(proj.isCompleted, isFalse);

      final jan13 = ScheduleEngine.resolveDay(
        date: DateKey(2027, 1, 13),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 26, 8, 0),
      );
      final jan15 = ScheduleEngine.resolveDay(
        date: DateKey(2027, 1, 15),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 26, 8, 0),
      );
      expect(jan13.doses.length, 1);
      expect(jan15.doses, isEmpty);
    });

    test('extra dose before startDate (Dec 22) pulls end date earlier; custom 2 units pulls by 2 days', () {
      final med = _qtyMed();
      final extra1 = DayOverride(
        id: 'e1',
        medicineId: med.id,
        overrideDate: DateKey(2026, 12, 22),
        timeKey: TimeOfDayKey(9, 0),
        overrideType: DayOverrideType.extraDose,
        unitsAmount: 1.0,
        createdAtMs: 2000,
      );
      final proj1 = ScheduleEngine.projectQuantityCourse(
        medicine: med,
        overrides: <DayOverride>[extra1],
        latestLogByKey: const <String, DoseLog>{},
      );
      expect(proj1.projectedEndDate, DateKey(2027, 1, 11));

      final extra2 = DayOverride(
        id: 'e2',
        medicineId: med.id,
        overrideDate: DateKey(2026, 12, 27),
        timeKey: TimeOfDayKey(9, 0),
        overrideType: DayOverrideType.extraDose,
        unitsAmount: 2.0,
        createdAtMs: 2001,
      );
      final proj2 = ScheduleEngine.projectQuantityCourse(
        medicine: med,
        overrides: <DayOverride>[extra2],
        latestLogByKey: const <String, DoseLog>{},
      );
      expect(proj2.projectedEndDate, DateKey(2027, 1, 9));
    });

    test('skipped dose or skipDay override does NOT consume supply and extends end date forward', () {
      final med = _qtyMed();
      final skipLog = DoseLog(
        id: 'l1',
        medicineId: med.id,
        scheduledDate: DateKey(2026, 12, 28),
        scheduledTime: TimeOfDayKey(9, 0),
        status: DoseLogStatus.skipped,
        actionAtMs: 5000,
      );
      final skipOv = DayOverride(
        id: 'o1',
        medicineId: med.id,
        overrideDate: DateKey(2026, 12, 30),
        overrideType: DayOverrideType.skipDay,
        createdAtMs: 5001,
      );
      final proj = ScheduleEngine.projectQuantityCourse(
        medicine: med,
        overrides: <DayOverride>[skipOv],
        latestLogByKey: ScheduleEngine.indexLatestLogs(<DoseLog>[skipLog]),
      );
      // 2 skipped scheduled days -> end date shifts from Jan 13 to Jan 17!
      expect(proj.projectedEndDate, DateKey(2027, 1, 17));
      // Skipped Dec 28 stays visible as Skipped (so user can Undo!).
      final dec28 = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 28),
        medicines: <Medicine>[med],
        overrides: <DayOverride>[skipOv],
        logs: <DoseLog>[skipLog],
        now: DateTime(2026, 12, 28, 10, 0),
      );
      expect(dec28.doses.single.state, DoseState.skipped);
    });

    test('fractional tablets (2.5 total, 1.0 per dose) allocate 0.5 on final dose with zero drift', () {
      final med = _qtyMed(total: 2.5, perDose: 1.0, interval: 1);
      final proj = ScheduleEngine.projectQuantityCourse(
        medicine: med,
        overrides: const <DayOverride>[],
        latestLogByKey: const <String, DoseLog>{},
      );
      expect(proj.plannedDosesCount, 3);
      expect(proj.projectedEndDate, DateKey(2026, 12, 28));
      expect(proj.unitsFor(DateKey(2026, 12, 26), TimeOfDayKey(9, 0)), 1.0);
      expect(proj.unitsFor(DateKey(2026, 12, 27), TimeOfDayKey(9, 0)), 1.0);
      expect(proj.unitsFor(DateKey(2026, 12, 28), TimeOfDayKey(9, 0)), 0.5);
      expect(proj.unitsFor(DateKey(2026, 12, 29), TimeOfDayKey(9, 0)), isNull);
    });

    test('completing course stops future notifications completely', () {
      final med = _qtyMed(total: 2, perDose: 1, interval: 1);
      final logs = <DoseLog>[
        DoseLog(
          id: 'l1',
          medicineId: med.id,
          scheduledDate: DateKey(2026, 12, 26),
          scheduledTime: TimeOfDayKey(9, 0),
          status: DoseLogStatus.taken,
          actionAtMs: 2000,
        ),
        DoseLog(
          id: 'l2',
          medicineId: med.id,
          scheduledDate: DateKey(2026, 12, 27),
          scheduledTime: TimeOfDayKey(9, 0),
          status: DoseLogStatus.taken,
          actionAtMs: 3000,
        ),
      ];
      final proj = ScheduleEngine.projectQuantityCourse(
        medicine: med,
        overrides: const <DayOverride>[],
        latestLogByKey: ScheduleEngine.indexLatestLogs(logs),
      );
      expect(proj.isCompleted, isTrue);
      expect(proj.remainingUnits, 0.0);

      final plan = NotificationPlanner.buildPlan(
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: logs,
        now: DateTime(2026, 12, 27, 10, 0),
        horizonDays: 10,
      );
      expect(plan.triggers, isEmpty);
    });
  });

  group('SQLite v1->v2 migration & .medr v3 round-trip', () {
    test('non-destructively migrates v1 DB to v2 and preserves existing end_date mode', () async {
      final dir = await Directory.systemTemp.createTemp('mr_mig_test_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final dbPath = '${dir.path}/legacy.db';
      databaseFactory = databaseFactoryFfi;

      // Build authentic v1 schema database.
      final v1Db = await openDatabase(
        dbPath,
        version: 1,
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
  recurrence_type TEXT NOT NULL,
  interval_days INTEGER NOT NULL DEFAULT 2,
  weekdays_mask INTEGER NOT NULL DEFAULT 0,
  anchor_date TEXT NOT NULL,
  start_date TEXT NOT NULL,
  end_date TEXT,
  is_paused INTEGER NOT NULL DEFAULT 0,
  paused_from TEXT,
  dose_times_json TEXT NOT NULL,
  notify_standard INTEGER NOT NULL DEFAULT 1,
  notify_full_screen INTEGER NOT NULL DEFAULT 0,
  notify_persistent INTEGER NOT NULL DEFAULT 0,
  notify_auto_nag INTEGER NOT NULL DEFAULT 1,
  nag_interval_minutes INTEGER NOT NULL DEFAULT 15,
  nag_max_repeats INTEGER NOT NULL DEFAULT 6,
  snooze_minutes INTEGER NOT NULL DEFAULT 15,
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
  note TEXT NOT NULL DEFAULT '',
  created_at_ms INTEGER NOT NULL
);
''');
          await db.insert('medicines', <String, Object?>{
            'id': 'legacy-1',
            'name': 'OldMed',
            'color_hex': 0xFF1F3F6B,
            'recurrence_type': 'everyNDays',
            'interval_days': 2,
            'anchor_date': '2026-12-01',
            'start_date': '2026-12-01',
            'end_date': '2026-12-31',
            'dose_times_json': '["09:00"]',
            'created_at_ms': 100,
            'updated_at_ms': 100,
          });
        },
      );
      await v1Db.close();

      // Reopen via AppDatabase (triggers v1 -> v2 migration).
      final v2Db = await AppDatabase.openAtPath(dbPath);
      addTearDown(v2Db.close);
      final repo = SqliteMedicineRepository(v2Db);
      final loaded = await repo.getMedicineById('legacy-1');
      expect(loaded, isNotNull);
      expect(loaded!.name, 'OldMed');
      expect(loaded.effectiveEndMode, CourseEndMode.date);
      expect(loaded.unitsPerDose, 1.0);
      expect(loaded.totalQuantity, isNull);

      // Save new quantity-based medicine & custom-unit extraDose cleanly.
      final q = _qtyMed(total: 7.5, perDose: 0.5);
      await repo.upsertMedicine(q);
      await repo.upsertOverrides(<DayOverride>[
        DayOverride(
          id: 'ov-u',
          medicineId: q.id,
          overrideDate: DateKey(2026, 12, 22),
          timeKey: TimeOfDayKey(9, 0),
          overrideType: DayOverrideType.extraDose,
          unitsAmount: 1.5,
          createdAtMs: 500,
        ),
      ]);
      final qBack = await repo.getMedicineById(q.id);
      expect(qBack!.effectiveEndMode, CourseEndMode.quantity);
      expect(qBack.totalQuantity, 7.5);
      expect(qBack.unitsPerDose, 0.5);
      final ovBack = (await repo.getAllOverrides()).single;
      expect(ovBack.unitsAmount, 1.5);
    });

    test('.medr v3 archive preserves quantity course fields and extraDose unitsAmount', () async {
      final repo = InMemoryMedicineRepository();
      final q = _qtyMed(total: 10, perDose: 0.5);
      await repo.upsertMedicine(q);
      await repo.upsertOverrides(<DayOverride>[
        DayOverride(
          id: 'ov-1',
          medicineId: q.id,
          overrideDate: DateKey(2026, 12, 22),
          timeKey: TimeOfDayKey(9, 0),
          overrideType: DayOverrideType.extraDose,
          unitsAmount: 2.0,
          createdAtMs: 500,
        ),
      ]);
      final svc = BackupService(repository: repo);
      final (bytes, env) = await svc.createMedrArchive(exportedAtMs: 1000);
      expect(env.schemaVersion, 3);
      final parsed = svc.parseAndVerifyMedr(filename: 'q.medr', archiveBytes: bytes);
      expect(parsed.isOk, isTrue);
      final medOut = parsed.valueOrNull!.payload.medicines.single;
      expect(medOut.effectiveEndMode, CourseEndMode.quantity);
      expect(medOut.totalQuantity, 10.0);
      expect(medOut.unitsPerDose, 0.5);
      expect(parsed.valueOrNull!.payload.overrides.single.unitsAmount, 2.0);
    });
  });

  group('UI: single Start Date, Quantity mode, Course Completed Archive & DayDetail fixes', () {
    testWidgets('editor shows single Start Date, collapsible rhythm anchor, and live quantity end date', (tester) async {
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
      await tester.drag(find.byType(ListView).first, const Offset(0, -700));
      await tester.pumpAndSettle();

      // Single Start Date by default; rhythm anchor is collapsed until toggled!
      final toggleFinder =
          find.textContaining('আগেই শুরু হয়ে থাকলে পরের খাওয়ার দিন দিন');
      expect(find.textContaining('শুরুর তারিখ:'), findsOneWidget);
      expect(toggleFinder, findsOneWidget);
      expect(find.textContaining('পরের খাওয়ার দিন:'), findsNothing);

      // Expand rhythm anchor cleanly (ensure it sits above the sticky Save bar).
      await tester.ensureVisible(toggleFinder);
      await tester.pumpAndSettle();
      await tester.tap(toggleFinder);
      await tester.pumpAndSettle();
      expect(find.textContaining('পরের খাওয়ার দিন:'), findsOneWidget);

      // Pick "মোট সংখ্যা" (quantity mode) and confirm live projected end date appears.
      final qtyTab = find.text('মোট সংখ্যা');
      await tester.ensureVisible(qtyTab);
      await tester.tap(qtyTab);
      await tester.pumpAndSettle();
      expect(find.textContaining('আনুমানিক শেষ:'), findsOneWidget);
      expect(find.textContaining('13 জানুয়ারি'), findsOneWidget);
    });

    testWidgets('completed quantity medicine shows Course completed badge and Archive button (no Refill)', (tester) async {
      tester.view.physicalSize = const Size(360, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = InMemoryMedicineRepository();
      final med = _qtyMed(total: 1, perDose: 1, interval: 1);
      await repo.upsertMedicine(med);
      await repo.upsertLog(
        DoseLog(
          id: 'done-1',
          medicineId: med.id,
          scheduledDate: DateKey(2026, 12, 26),
          scheduledTime: TimeOfDayKey(9, 0),
          status: DoseLogStatus.taken,
          actionAtMs: 5000,
        ),
      );
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 26, 10, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      await ctrl.initialize();

      await tester.pumpWidget(
        MaterialApp(
          home: MedicinesScreen(
            controller: ctrl,
            onAddMedicine: () {},
            onAddTemplate: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Course completed'), findsOneWidget);
      expect(find.text('Archive'), findsOneWidget);
      expect(find.textContaining('Refill'), findsNothing);
    });

    testWidgets('DayDetailSheet on non-today rest day hides duplicate date and shows বিরতি (not আজকে বিরতি)', (tester) async {
      tester.view.physicalSize = const Size(360, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = InMemoryMedicineRepository();
      await repo.saveSettings(const AppSettings(localeCode: 'bn'));
      await repo.upsertMedicine(_qtyMed(start: DateKey(2026, 12, 26)));
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 26, 10, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      await ctrl.initialize();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showDayDetailSheet(
                  ctx,
                  controller: ctrl,
                  date: DateKey(2026, 12, 22),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('মঙ্গলবার, 22 ডিসেম্বর 2026'), findsOneWidget);
      expect(find.text('মঙ্গল, 22 ডিসেম্বর'), findsNothing);
      expect(find.text('বিরতি'), findsOneWidget);
      expect(find.text('আজকে বিরতি'), findsNothing);
      expect(find.text('আজ কোনো ওষুধ নেই'), findsNothing);
    });
  });
}
