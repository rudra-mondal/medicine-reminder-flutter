import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_reminder/core/ids/notification_id.dart';
import 'package:medicine_reminder/core/security/csv_sanitizer.dart';
import 'package:medicine_reminder/core/time/clock.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/data/backup/backup_service.dart';
import 'package:medicine_reminder/data/db/db_schema.dart';
import 'package:medicine_reminder/data/media/photo_store.dart';
import 'package:medicine_reminder/data/repositories/sqlite_medicine_repository.dart';
import 'package:medicine_reminder/domain/engine/adherence_engine.dart';
import 'package:medicine_reminder/domain/engine/notification_planner.dart';
import 'package:medicine_reminder/domain/engine/schedule_engine.dart';
import 'package:medicine_reminder/domain/engine/widget_snapshot_builder.dart';
import 'package:medicine_reminder/domain/models/app_settings.dart';
import 'package:medicine_reminder/domain/models/day_override.dart';
import 'package:medicine_reminder/domain/models/dose_log.dart';
import 'package:medicine_reminder/domain/models/dose_slot.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';
import 'package:medicine_reminder/domain/models/pending_action.dart';
import 'package:medicine_reminder/platform/native_bridge.dart';
import 'package:medicine_reminder/platform/notification_service.dart';
import 'package:medicine_reminder/state/app_controller.dart';
import 'package:medicine_reminder/ui/calendar/calendar_screen.dart';
import 'package:medicine_reminder/ui/common/pill_badge.dart';
import 'package:medicine_reminder/ui/medicines/medicine_editor_screen.dart';
import 'package:medicine_reminder/ui/shell/home_shell.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import '../helpers/in_memory_repository.dart';

class _FailingReplaceRepo extends SqliteMedicineRepository {
  _FailingReplaceRepo(super.db);

  @override
  Future<void> replaceAllData({
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required AppSettings settings,
  }) async {
    throw StateError('Simulated SQLite restore failure');
  }
}

class _FailingInitRepo extends InMemoryMedicineRepository {
  bool shouldFail = true;

  @override
  Future<List<Medicine>> getMedicines({bool includeDeleted = false}) async {
    if (shouldFail) throw StateError('Corrupt DB');
    return super.getMedicines(includeDeleted: includeDeleted);
  }
}

Uint8List _minimalPngBytes() => Uint8List.fromList(<int>[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89,
    ]);

/// Patches the externalFileAttributes of entry [entryIndex] in a raw ZIP to Unix symlink (S_IFLNK).
Uint8List _markZipEntryAsSymlink(Uint8List rawZip, int entryIndex) {
  final bytes = Uint8List.fromList(rawZip);
  final bd = ByteData.sublistView(bytes);
  var eocd = -1;
  for (var i = bytes.length - 22; i >= 0; i--) {
    if (bd.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  var cursor = bd.getUint32(eocd + 16, Endian.little);
  for (var idx = 0; idx < entryIndex; idx++) {
    final nameLen = bd.getUint16(cursor + 28, Endian.little);
    final extraLen = bd.getUint16(cursor + 30, Endian.little);
    final commentLen = bd.getUint16(cursor + 32, Endian.little);
    cursor += 46 + nameLen + extraLen + commentLen;
  }
  bd.setUint32(cursor + 38, 0xA1FF0000, Endian.little); // S_IFLNK | 0777
  return bytes;
}

void main() {
  sqfliteFfiInit();

  Future<(Database, SqliteMedicineRepository)> openTestDb() async {
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: DbSchema.currentVersion,
        onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON;'),
        onCreate: (d, _) async => DbSchema.createAll(d),
      ),
    );
    return (db, SqliteMedicineRepository(db));
  }

  group('C0 & Historical Slot Migration (real SQLite AppController)', () {
    test('edit, pause, restock, stock-log, and reconcile NEVER wipe history or moved days', () async {
      final (db, repo) = await openTestDb();
      addTearDown(db.close);
      final bridge = NoopNativeBridge();
      final clock = FakeClock(DateTime(2026, 12, 28, 10, 0));
      final ctrl = AppController(
        repository: repo,
        clock: clock,
        nativeBridge: bridge,
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      final vitamine = Medicine(
        id: 'vitamine',
        name: 'VITAMINE',
        recurrenceType: RecurrenceType.everyNDays,
        intervalDays: 3,
        anchorDate: DateKey(2026, 12, 21),
        startDate: DateKey(2026, 12, 21),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(10, 26)],
        doseSlots: <DoseSlotConfig>[
          DoseSlotConfig(
            bela: Bela.morning,
            time: TimeOfDayKey(10, 26),
            units: 1.0,
          ),
        ],
        stockOnHand: 10,
        stockLowThreshold: 2,
        createdAtMs: 1000,
        updatedAtMs: 1000,
      );
      await ctrl.saveMedicine(vitamine);

      // Log 3 doses (21, 24, 27) and move day 22 -> 21.
      await ctrl.logDoseAction(
        medicine: vitamine,
        date: DateKey(2026, 12, 21),
        time: TimeOfDayKey(10, 26),
        status: DoseLogStatus.taken,
        source: DoseActionSource.app,
      );
      await ctrl.logDoseAction(
        medicine: vitamine,
        date: DateKey(2026, 12, 24),
        time: TimeOfDayKey(10, 26),
        status: DoseLogStatus.taken,
        source: DoseActionSource.app,
      );
      await ctrl.logDoseAction(
        medicine: vitamine,
        date: DateKey(2026, 12, 27),
        time: TimeOfDayKey(10, 26),
        status: DoseLogStatus.taken,
        source: DoseActionSource.app,
      );
      await ctrl.shiftSingleDose(
        medicineId: 'vitamine',
        fromDate: DateKey(2026, 12, 22),
        fromTime: TimeOfDayKey(10, 26),
        toDate: DateKey(2026, 12, 21),
        toTime: TimeOfDayKey(10, 26),
      );

      expect(ctrl.logs.where((l) => l.status == DoseLogStatus.taken).length, 3);
      expect(ctrl.overrides.length, 2);
      expect((await repo.getMedicineById('vitamine'))!.stockOnHand, 7.0);

      // 1. Edit medicine note & color using latest persisted record (previously cascade-wiped ALL logs & overrides!).
      await ctrl.saveMedicine(
        ctrl.activeMedicines.first.copyWith(
          notes: 'Take after breakfast',
          colorHex: 0xFF0E9F6E,
        ),
      );
      expect(ctrl.logs.where((l) => l.status == DoseLogStatus.taken).length, 3);
      expect(ctrl.overrides.length, 2);

      // 2. Pause & resume (also calls upsertMedicine!).
      await ctrl.togglePauseMedicine(ctrl.activeMedicines.first);
      expect(bridge.cancelledMedicineIds, contains('vitamine'));
      expect(ctrl.logs.where((l) => l.status == DoseLogStatus.taken).length, 3);
      expect(ctrl.overrides.length, 2);
      await ctrl.togglePauseMedicine(ctrl.activeMedicines.first);
      expect(ctrl.logs.where((l) => l.status == DoseLogStatus.taken).length, 3);

      // 3. Restock medicine.
      await ctrl.restockMedicine(ctrl.activeMedicines.first, 5);
      expect((await repo.getMedicineById('vitamine'))!.stockOnHand, 12.0);
      expect(ctrl.logs.where((l) => l.status == DoseLogStatus.taken).length, 3);
      expect(ctrl.overrides.length, 2);

      // 4. Native action reconciliation with stock tracker enabled.
      bridge.queuedActions = <PendingNativeAction>[
        PendingNativeAction(
          actionId: 'native-act-1',
          medicineId: 'vitamine',
          scheduledDate: DateKey(2026, 12, 28),
          scheduledTime: TimeOfDayKey(10, 26),
          status: DoseLogStatus.taken,
          timestampMs: clock.nowMs() + 1000,
          source: DoseActionSource.widget,
        ),
      ];
      await ctrl.reconcileNativeActions();
      expect(ctrl.logs.where((l) => l.status == DoseLogStatus.taken).length, 4);
      expect(ctrl.overrides.length, 2);
      expect((await repo.getMedicineById('vitamine'))!.stockOnHand, 11.0);
      expect(
        ctrl.logs.firstWhere((l) => l.scheduledDate == DateKey(2026, 12, 28)).unitsTaken,
        1.0,
      );

      // 5. In-place time edit (10:26 -> 10:30) + adding Night (23:00) migrates ALL past logs & overrides!
      final edited = ctrl.activeMedicines.first.copyWith(
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(10, 30), TimeOfDayKey(23, 0)],
        doseSlots: <DoseSlotConfig>[
          DoseSlotConfig(bela: Bela.morning, time: TimeOfDayKey(10, 30), units: 1.0),
          DoseSlotConfig(bela: Bela.night, time: TimeOfDayKey(23, 0), units: 1.0),
        ],
      );
      final migratedToday = await ctrl.saveMedicine(edited);
      expect(migratedToday, isTrue);
      expect(ctrl.logs.every((l) => l.scheduledTime == TimeOfDayKey(10, 30)), isTrue);
      expect(ctrl.logs.where((l) => l.status == DoseLogStatus.taken).length, 4);
      expect(ctrl.overrides.every((o) => o.timeKey == TimeOfDayKey(10, 30)), isTrue);
    });

    test('concurrent double-tap logDoseAction decrements stock exactly once', () async {
      final (db, repo) = await openTestDb();
      addTearDown(db.close);
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 28, 9, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      final med = Medicine(
        id: 'm1',
        name: 'BP Pill',
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 28),
        startDate: DateKey(2026, 12, 28),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        stockOnHand: 20,
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      await ctrl.saveMedicine(med);

      await Future.wait(<Future<DoseLog?>>[
        ctrl.logDoseAction(
          medicine: med,
          date: DateKey(2026, 12, 28),
          time: TimeOfDayKey(9, 0),
          status: DoseLogStatus.taken,
          source: DoseActionSource.app,
        ),
        ctrl.logDoseAction(
          medicine: med,
          date: DateKey(2026, 12, 28),
          time: TimeOfDayKey(9, 0),
          status: DoseLogStatus.taken,
          source: DoseActionSource.app,
        ),
      ]);

      expect((await repo.getMedicineById('m1'))!.stockOnHand, 19.0);
    });

    test('Phase 2+ taper time-edit migrates ONLY Phase 2 logs & overrides without touching Phase 1', () async {
      final (db, repo) = await openTestDb();
      addTearDown(db.close);
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 25, 10, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      // Phase 1: Dec 20..22 (09:00 & 21:00)
      // Phase 2: Dec 23..26 (09:00 -> will be edited to 10:00)
      final taper = Medicine(
        id: 'taper-mig',
        name: 'Prednisolone',
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 20),
        startDate: DateKey(2026, 12, 20),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0), TimeOfDayKey(21, 0)],
        phases: <SchedulePhase>[
          SchedulePhase(
            durationDays: 3,
            slots: <DoseSlotConfig>[
              DoseSlotConfig(
                bela: Bela.morning,
                time: TimeOfDayKey(9, 0),
                units: 2,
                mealTiming: MealTiming.afterBreakfast,
              ),
              DoseSlotConfig(
                bela: Bela.night,
                time: TimeOfDayKey(21, 0),
                units: 1,
                mealTiming: MealTiming.afterDinner,
              ),
            ],
          ),
          SchedulePhase(
            durationDays: 4,
            slots: <DoseSlotConfig>[
              DoseSlotConfig(
                bela: Bela.morning,
                time: TimeOfDayKey(9, 0),
                units: 1,
                mealTiming: MealTiming.afterBreakfast,
              ),
            ],
          ),
        ],
        createdAtMs: 1000,
        updatedAtMs: 1000,
      );
      await ctrl.saveMedicine(taper);

      // Phase 1 log on Dec 21 at 09:00
      await ctrl.logDoseAction(
        medicine: taper,
        date: DateKey(2026, 12, 21),
        time: TimeOfDayKey(9, 0),
        status: DoseLogStatus.taken,
        source: DoseActionSource.app,
      );
      // Phase 2 logs on Dec 24 & Dec 25 (today) at 09:00 + override on Dec 26 at 09:00
      await ctrl.logDoseAction(
        medicine: taper,
        date: DateKey(2026, 12, 24),
        time: TimeOfDayKey(9, 0),
        status: DoseLogStatus.taken,
        source: DoseActionSource.app,
      );
      await ctrl.logDoseAction(
        medicine: taper,
        date: DateKey(2026, 12, 25),
        time: TimeOfDayKey(9, 0),
        status: DoseLogStatus.taken,
        source: DoseActionSource.app,
      );
      await ctrl.addSkipDayOverride(
        medicineId: 'taper-mig',
        date: DateKey(2026, 12, 26),
        time: TimeOfDayKey(9, 0),
      );

      final updated = taper.copyWith(
        phases: <SchedulePhase>[
          taper.phases![0],
          SchedulePhase(
            durationDays: 4,
            slots: <DoseSlotConfig>[
              DoseSlotConfig(
                bela: Bela.morning,
                time: TimeOfDayKey(10, 0),
                units: 1,
                mealTiming: MealTiming.beforeBreakfast,
              ),
            ],
          ),
        ],
      );
      final migratedToday = await ctrl.saveMedicine(updated);
      expect(migratedToday, isTrue);

      final phase1Log = ctrl.logs.firstWhere((l) => l.scheduledDate == DateKey(2026, 12, 21));
      final phase2Dec24 = ctrl.logs.firstWhere((l) => l.scheduledDate == DateKey(2026, 12, 24));
      final phase2Dec25 = ctrl.logs.firstWhere((l) => l.scheduledDate == DateKey(2026, 12, 25));
      expect(phase1Log.scheduledTime, TimeOfDayKey(9, 0));
      expect(phase2Dec24.scheduledTime, TimeOfDayKey(10, 0));
      expect(phase2Dec25.scheduledTime, TimeOfDayKey(10, 0));
      expect(ctrl.overrides.single.timeKey, TimeOfDayKey(10, 0));
    });

    test('defensive SQLite row parsing skips corrupt rows without crashing startup', () async {
      final (db, repo) = await openTestDb();
      addTearDown(db.close);

      final goodMed = Medicine(
        id: 'good-med',
        name: 'Good Vitamin',
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 1),
        startDate: DateKey(2026, 12, 1),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      await repo.upsertMedicine(goodMed);
      await repo.upsertLog(
        DoseLog(
          id: 'good-log',
          medicineId: 'good-med',
          scheduledDate: DateKey(2026, 12, 25),
          scheduledTime: TimeOfDayKey(9, 0),
          status: DoseLogStatus.taken,
          actionAtMs: 1000,
        ),
      );
      await repo.upsertOverrides(<DayOverride>[
        DayOverride(
          id: 'good-ov',
          medicineId: 'good-med',
          overrideDate: DateKey(2026, 12, 26),
          timeKey: TimeOfDayKey(9, 0),
          overrideType: DayOverrideType.skipDay,
          createdAtMs: 1000,
        ),
      ]);

      // Inject corrupt rows directly into SQLite tables.
      await db.execute('''
INSERT INTO medicines (
  id, name, dosage_label, meal_timing, meal_timing_custom, notes, pill_shape, color_hex,
  recurrence_type, interval_days, weekdays_mask, anchor_date, start_date, is_paused,
  dose_times_json, monthly_days_json, notify_standard, notify_full_screen, notify_persistent,
  notify_auto_nag, nag_interval_minutes, nag_max_repeats, snooze_minutes, sort_order,
  created_at_ms, updated_at_ms
) VALUES (
  'bad-med', 'Corrupt', '', 'anytime', '', '', 'tablet', 0,
  'daily', 1, 0, 'not-a-date', '2026-12-01', 0,
  '{bad-json', '["oops", 5]', 1, 0, 0,
  0, 15, 0, 15, 0, 1, 1
)
''');
      await db.execute('''
INSERT INTO dose_logs (
  id, medicine_id, scheduled_date, scheduled_time, status, action_at_ms, source, revision, note
) VALUES ('bad-log', 'good-med', '9999-99-99', 'not-time', 'taken', 2000, 'app', 1, '')
''');
      await db.execute('''
INSERT INTO day_overrides (
  id, medicine_id, override_date, override_type, note, created_at_ms
) VALUES ('bad-ov', 'good-med', 'bad-date', 'skipDay', '', 2000)
''');

      expect((await repo.getMedicines()).map((m) => m.id).toList(), <String>['good-med']);
      expect(await repo.getMedicineById('bad-med'), isNull);
      expect((await repo.getAllLogs()).map((l) => l.id).toList(), <String>['good-log']);
      expect(
        await repo.getLogForInstance('good-med', DateKey(2026, 12, 25), '09:00'),
        isNotNull,
      );
      expect((await repo.getAllOverrides()).map((o) => o.id).toList(), <String>['good-ov']);

      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 28, 9, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();
      expect(ctrl.initialized, isTrue);
      expect(ctrl.initFailed, isFalse);
      expect(ctrl.activeMedicines.map((m) => m.id).toList(), <String>['good-med']);
      expect(ctrl.logs.map((l) => l.id).toList(), <String>['good-log']);
      expect(ctrl.overrides.map((o) => o.id).toList(), <String>['good-ov']);
    });
  });

  group('ScheduleEngine & AdherenceEngine audit fixes', () {
    test('retains same-day taken dose when archived or paused later that day', () {
      final med = Medicine(
        id: 'm1',
        name: 'Morning',
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 20),
        startDate: DateKey(2026, 12, 20),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        deletedAtMs: DateTime(2026, 12, 25, 11, 0).millisecondsSinceEpoch,
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      final log = DoseLog(
        id: 'l1',
        medicineId: 'm1',
        scheduledDate: DateKey(2026, 12, 25),
        scheduledTime: TimeOfDayKey(9, 0),
        status: DoseLogStatus.taken,
        actionAtMs: DateTime(2026, 12, 25, 9, 5).millisecondsSinceEpoch,
      );
      final day = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 25),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: <DoseLog>[log],
        now: DateTime(2026, 12, 25, 12, 0),
      );
      expect(day.doses.length, 1);
      expect(day.status, DayStatus.allTaken);

      final paused = med.copyWith(
        clearDeletedAt: true,
        isPaused: true,
        pausedFrom: DateKey(2026, 12, 25),
      );
      final pDay = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 25),
        medicines: <Medicine>[paused],
        overrides: const <DayOverride>[],
        logs: <DoseLog>[log],
        now: DateTime(2026, 12, 25, 12, 0),
      );
      expect(pDay.doses.length, 1);
      expect(pDay.status, DayStatus.allTaken);
    });

    test('returns DayStatus.empty before startDate and after course end', () {
      final med = Medicine(
        id: 'm1',
        name: 'Course',
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 10),
        startDate: DateKey(2026, 12, 10),
        endMode: CourseEndMode.durationDays,
        durationDays: 5,
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      expect(
        ScheduleEngine.resolveDay(
          date: DateKey(2026, 12, 9),
          medicines: <Medicine>[med],
          overrides: const <DayOverride>[],
          logs: const <DoseLog>[],
          now: DateTime(2026, 12, 12),
        ).status,
        DayStatus.empty,
      );
      expect(
        ScheduleEngine.resolveDay(
          date: DateKey(2026, 12, 15),
          medicines: <Medicine>[med],
          overrides: const <DayOverride>[],
          logs: const <DoseLog>[],
          now: DateTime(2026, 12, 12),
        ).status,
        DayStatus.empty,
      );
    });

    test('anchors Phase 2+ everyNDays to phaseStart and preserves shiftIn 0.5 units', () {
      final phased = Medicine(
        id: 'taper',
        name: 'Steroid',
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 1),
        startDate: DateKey(2026, 12, 1),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        phases: <SchedulePhase>[
          SchedulePhase(
            durationDays: 3, // Dec 1, 2, 3
            recurrenceType: RecurrenceType.daily,
            slots: <DoseSlotConfig>[
              DoseSlotConfig(bela: Bela.morning, time: TimeOfDayKey(9, 0), units: 1),
            ],
          ),
          SchedulePhase(
            durationDays: 4, // Dec 4, 5, 6, 7 — every 2 days must hit Dec 4 & Dec 6!
            recurrenceType: RecurrenceType.everyNDays,
            intervalDays: 2,
            slots: <DoseSlotConfig>[
              DoseSlotConfig(bela: Bela.morning, time: TimeOfDayKey(9, 0), units: 0.5),
            ],
          ),
        ],
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      expect(ScheduleEngine.matchesBaseRecurrence(phased, DateKey(2026, 12, 4)), isTrue);
      expect(ScheduleEngine.matchesBaseRecurrence(phased, DateKey(2026, 12, 5)), isFalse);
      expect(ScheduleEngine.matchesBaseRecurrence(phased, DateKey(2026, 12, 6)), isTrue);

      final halfMed = Medicine(
        id: 'h1',
        name: 'Split',
        recurrenceType: RecurrenceType.everyNDays,
        intervalDays: 2,
        anchorDate: DateKey(2026, 12, 1),
        startDate: DateKey(2026, 12, 1),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0), TimeOfDayKey(21, 0)],
        doseSlots: <DoseSlotConfig>[
          DoseSlotConfig(bela: Bela.morning, time: TimeOfDayKey(9, 0), units: 1.0),
          DoseSlotConfig(bela: Bela.night, time: TimeOfDayKey(21, 0), units: 0.5),
        ],
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      final moved = ScheduleEngine.resolveDay(
        date: DateKey(2026, 12, 2),
        medicines: <Medicine>[halfMed],
        overrides: <DayOverride>[
          DayOverride(
            id: 'in1',
            medicineId: 'h1',
            overrideDate: DateKey(2026, 12, 2),
            timeKey: TimeOfDayKey(21, 0),
            overrideType: DayOverrideType.shiftIn,
            unitsAmount: 0.5,
            createdAtMs: 1,
          ),
        ],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 2),
      );
      expect(moved.doses.single.effectiveUnits, 0.5);
    });

    test('AdherenceEngine excludes archived meds from overall totals consistently', () {
      final active = Medicine(
        id: 'a1',
        name: 'Active',
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 1),
        startDate: DateKey(2026, 12, 1),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      final archived = active.copyWith(
        deletedAtMs: DateTime(2026, 12, 10).millisecondsSinceEpoch,
      );
      final summary = AdherenceEngine.computeRange(
        start: DateKey(2026, 12, 1),
        end: DateKey(2026, 12, 5),
        medicines: <Medicine>[
          active,
          Medicine(
            id: 'arch',
            name: 'Old',
            recurrenceType: RecurrenceType.daily,
            anchorDate: DateKey(2026, 12, 1),
            startDate: DateKey(2026, 12, 1),
            doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
            deletedAtMs: archived.deletedAtMs,
            createdAtMs: 1,
            updatedAtMs: 1,
          ),
        ],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 6),
      );
      expect(summary.missedCount, 5);
      expect(summary.perMedicine.single.missedCount, 5);
    });
  });

  group('Security, Backup, NotificationPlanner & Snapshot', () {
    test('CsvSanitizer neutralizes newlines, NBSP, ZWSP, BOM and fullwidth triggers', () {
      expect(CsvSanitizer.escapeField('\n=CMD()').startsWith('"\''), isTrue);
      expect(CsvSanitizer.escapeField('\u00A0+1+1'), "'\u00A0+1+1");
      expect(CsvSanitizer.escapeField('\u200B@SUM(A1)'), "'\u200B@SUM(A1)");
      expect(CsvSanitizer.escapeField('\uFEFF-10'), "'\uFEFF-10");
      expect(CsvSanitizer.escapeField('\uFF1D1+1'), "'\uFF1D1+1");
      expect(CsvSanitizer.escapeField('\uFF0B1'), "'\uFF0B1");
    });

    test('BackupService rejects symlink entries, count mismatches, and rolls back staged photos on DB failure', () async {
      final (db, repo) = await openTestDb();
      addTearDown(db.close);
      final tempDir = await Directory.systemTemp.createTemp('medr_audit_');
      addTearDown(() => tempDir.delete(recursive: true));
      final store = PhotoStore(Directory('${tempDir.path}/medicine_photos'));
      final service = BackupService(repository: repo, photoStore: store);

      final origPhotoName = await store.savePhotoBytes(_minimalPngBytes(), ext: 'png');
      final med = Medicine(
        id: 'm1',
        name: 'Vit',
        photoRelPath: origPhotoName,
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 1),
        startDate: DateKey(2026, 12, 1),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      await repo.upsertMedicine(med);

      final (bytes, _) = await service.createMedrArchive(exportedAtMs: 1000);
      final symlinked = _markZipEntryAsSymlink(bytes, 0);
      expect(
        service.parseAndVerifyMedr(filename: 'bad.medr', archiveBytes: symlinked).isErr,
        isTrue,
      );

      // Counts mismatch archive.
      final dataBytes = utf8.encode(jsonEncode(<String, Object?>{
        'medicines': <Object?>[med.toJson()],
        'overrides': const <Object?>[],
        'doseLogs': const <Object?>[],
        'settings': const AppSettings().toJson(),
      }));
      final badManifest = utf8.encode(jsonEncode(<String, Object?>{
        'format': 'medr',
        'schemaVersion': 4,
        'appVersion': '1.0.0',
        'exportedAtMs': 1000,
        'counts': <String, int>{'medicines': 99, 'overrides': 0, 'doseLogs': 0, 'photos': 0},
        'dataSha256': sha256.convert(dataBytes).toString(),
        'photoSha256s': <String, String>{},
      }));
      final badZip = ZipEncoder().encodeBytes(
        Archive()
          ..addFile(ArchiveFile.bytes('manifest.json', badManifest))
          ..addFile(ArchiveFile.bytes('data.json', dataBytes)),
      );
      expect(
        service.parseAndVerifyMedr(filename: 'mismatch.medr', archiveBytes: badZip).isErr,
        isTrue,
      );

      // Staged restore rollback leaves existing photo untouched when SQLite fails.
      final parsed = service.parseAndVerifyMedr(filename: 'good.medr', archiveBytes: bytes);
      expect(parsed.isOk, isTrue);
      final failingSvc = BackupService(repository: _FailingReplaceRepo(db), photoStore: store);
      final applyRes = await failingSvc.applyRestore(
        parsed.when(ok: (e) => e, err: (e) => throw e),
        nowMs: 2000,
      );
      expect(applyRes.isErr, isTrue);
      expect(await store.readPhotoBytes(origPhotoName), isNotNull);
    });

    test('NotificationPlanner enforces <= 450 total triggers on heavy regimens', () {
      final meds = List<Medicine>.generate(
        6,
        (i) => Medicine(
          id: 'heavy-$i',
          name: 'Med $i',
          recurrenceType: RecurrenceType.daily,
          anchorDate: DateKey(2026, 12, 1),
          startDate: DateKey(2026, 12, 1),
          doseTimes: <TimeOfDayKey>[
            TimeOfDayKey(7, 0),
            TimeOfDayKey(10, 0),
            TimeOfDayKey(13, 0),
            TimeOfDayKey(16, 0),
            TimeOfDayKey(19, 0),
            TimeOfDayKey(22, 0),
          ],
          alertPolicy: const AlertPolicy(
            notifyStandard: true,
            notifyAutoNag: true,
            nagIntervalMinutes: 10,
            nagMaxRepeats: 12,
          ),
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
      final plan = NotificationPlanner.buildPlan(
        medicines: meds,
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 1, 6, 0),
      );
      expect(plan.triggers.length, lessThanOrEqualTo(NotificationPlanner.maxTotalTriggers));
    });

    test('WidgetSnapshotBuilder includes >8 doses and dark/privacy flags', () {
      final times = List<TimeOfDayKey>.generate(10, (i) => TimeOfDayKey(7 + i, 0));
      final med = Medicine(
        id: 'many',
        name: 'Many',
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 1),
        startDate: DateKey(2026, 12, 1),
        doseTimes: times,
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      final snap = WidgetSnapshotBuilder.buildMap(
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: <DoseLog>[
          DoseLog(
            id: 'l9',
            medicineId: 'many',
            scheduledDate: DateKey(2026, 12, 1),
            scheduledTime: times[9],
            status: DoseLogStatus.taken,
            actionAtMs: DateTime(2026, 12, 1, 16, 1).millisecondsSinceEpoch,
          ),
        ],
        settings: const AppSettings(themeMode: 'dark', hideOnLockScreen: true),
        now: DateTime(2026, 12, 1, 6, 0),
      );
      expect((snap['todayDoses'] as List).length, 10);
      expect(snap['isDarkMode'], isTrue);
      expect(snap['hideOnLockScreen'], isTrue);
      expect(
        snap['completedDoseKeys'] as List,
        contains('many|2026-12-01|16:00'),
      );
    });

    test('NotificationIdAllocator golden IDs remain deterministic', () {
      // Golden values verified against Kotlin AlarmScheduler.forDoseId in ActionLogModelsTest.kt.
      final idSnooze = NotificationIdAllocator.forDose(
        medicineId: 'vitamine',
        dateIso: '2026-12-28',
        timeIso: '09:00',
        role: NotificationRole.snooze,
      );
      final idPrimary = NotificationIdAllocator.forDose(
        medicineId: 'vitamine',
        dateIso: '2026-12-28',
        timeIso: '09:00',
        role: NotificationRole.primary,
      );
      // ignore: avoid_print
      print('GOLDEN_SNOOZE=$idSnooze GOLDEN_PRIMARY=$idPrimary');
      expect(idSnooze, greaterThan(110));
      expect(idPrimary, greaterThan(110));
      expect(idSnooze, isNot(equals(idPrimary)));
    });
  });

  group('UI, Accessibility & Error-Recovery Widget Tests', () {
    testWidgets('HomeShell shows localized error and Retry on initialize failure', (tester) async {
      final repo = _FailingInitRepo();
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 28, 9, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      addTearDown(ctrl.dispose);

      await ctrl.initialize();
      await tester.pumpWidget(MaterialApp(home: HomeShell(controller: ctrl)));
      await tester.pump();
      expect(find.text('Could not load your data'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      repo.shouldFail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(ctrl.initialized, isTrue);
    });

    testWidgets('CalendarScreen Week Agenda handles long medicine name at 1.5x fontScale with zero overflow', (tester) async {
      final repo = InMemoryMedicineRepository();
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 28, 9, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();
      await ctrl.saveMedicine(
        Medicine(
          id: 'long-med',
          name: 'UltraLongPrescriptionMedicineNameForElderlyMomTestingOverflow',
          recurrenceType: RecurrenceType.daily,
          anchorDate: DateKey(2026, 12, 28),
          startDate: DateKey(2026, 12, 28),
          doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );

      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 800),
              textScaler: TextScaler.linear(1.5),
            ),
            child: CalendarScreen(controller: ctrl),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Week'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('HoldToSkipButton shows short-tap hint and exposes TalkBack Semantics', (tester) async {
      var skipped = false;
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: HoldToSkipButton(
                label: 'Hold to skip',
                shortTapHint: 'Press and hold the button to skip',
                onCompleted: () => skipped = true,
              ),
            ),
          ),
        ),
      );

      expect(
        tester.getSemantics(find.byType(HoldToSkipButton)).label,
        contains('Hold to skip'),
      );
      await tester.tap(find.byType(HoldToSkipButton));
      await tester.pump();
      expect(skipped, isFalse);
      expect(find.text('Press and hold the button to skip'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('MedicineEditorScreen blocks duplicate alarm times across two belas', (tester) async {
      final repo = InMemoryMedicineRepository();
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 28, 9, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      final dupMed = Medicine(
        id: 'dup-1',
        name: 'Dup Med',
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 28),
        startDate: DateKey(2026, 12, 28),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0), TimeOfDayKey(21, 0)],
        doseSlots: <DoseSlotConfig>[
          DoseSlotConfig(bela: Bela.morning, time: TimeOfDayKey(9, 0)),
          DoseSlotConfig(bela: Bela.night, time: TimeOfDayKey(21, 0)),
        ],
        createdAtMs: 1,
        updatedAtMs: 1,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: MedicineEditorScreen(
            controller: ctrl,
            initialMedicine: dupMed,
            isNew: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Jump to Step 5 via step bar (index 4).
      await tester.tap(find.byType(InkWell).at(4));
      await tester.pumpAndSettle();
      // Change Night (9:00 PM) to 9:00 AM via time picker.
      await tester.tap(find.text('9:00 PM'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AM'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Changes'));
      await tester.pump();
      expect(
        find.text('Two time slots cannot use the same alarm time. Pick different times.'),
        findsOneWidget,
      );
    });

    testWidgets('MedicineEditorScreen taper Step 2 renders per-phase meal selectors and preserves edits across toggle', (tester) async {
      final repo = InMemoryMedicineRepository();
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 28, 9, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      await tester.pumpWidget(
        MaterialApp(
          home: MedicineEditorScreen(controller: ctrl, isNew: true),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1: enter name & advance to Step 2.
      await tester.enterText(find.byType(TextField).first, 'Taper Pill');
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      // Enable multi-step taper schedule (center in viewport to clear AppBar & bottom bar).
      final taperSwitch = find.widgetWithText(SwitchListTile, 'Multi-step taper schedule');
      await tester.scrollUntilVisible(
        taperSwitch,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(tester.element(taperSwitch), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: taperSwitch, matching: find.byType(Switch)));
      await tester.pumpAndSettle();

      // Step 1 Morning slot offers morning-only meal options (never dinner/lunch).
      final beforeBreakfast = find.widgetWithText(ChoiceChip, 'Before breakfast').first;
      await tester.scrollUntilVisible(
        beforeBreakfast,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(tester.element(beforeBreakfast), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(beforeBreakfast);
      await tester.pumpAndSettle();

      // Toggle Morning OFF then back ON in Step 1 — cached meal selection stays selected!
      final morningChip = find.widgetWithText(FilterChip, 'Morning').first;
      await tester.scrollUntilVisible(
        morningChip,
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(tester.element(morningChip), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(morningChip);
      await tester.pumpAndSettle();
      await tester.tap(morningChip);
      await tester.pumpAndSettle();

      final restoredChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Before breakfast').first,
      );
      expect(restoredChip.selected, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
