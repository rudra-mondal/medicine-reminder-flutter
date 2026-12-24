import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/data/db/db_schema.dart';
import 'package:medicine_reminder/data/repositories/sqlite_medicine_repository.dart';
import 'package:medicine_reminder/domain/models/app_settings.dart';
import 'package:medicine_reminder/domain/models/day_override.dart';
import 'package:medicine_reminder/domain/models/dose_log.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late Database db;
  late SqliteMedicineRepository repo;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: DbSchema.currentVersion,
        onConfigure: (d) async => d.execute('PRAGMA foreign_keys = ON;'),
        onCreate: (d, _) async => DbSchema.createAll(d),
      ),
    );
    repo = SqliteMedicineRepository(db);
  });

  tearDown(() async => db.close());

  Medicine makeMed(String id, {int interval = 2}) => Medicine(
        id: id,
        name: 'Medicine $id',
        recurrenceType: RecurrenceType.everyNDays,
        intervalDays: interval,
        anchorDate: DateKey(2026, 1, 1),
        startDate: DateKey(2026, 1, 1),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        createdAtMs: 1000,
        updatedAtMs: 1000,
      );

  test('enforces CHECK constraints and FK cascade delete', () async {
    expect(
      () => db.insert('medicines', <String, Object?>{
        'id': 'bad',
        'name': 'Bad',
        'color_hex': 0xFF0D7C72,
        'recurrence_type': 'everyNDays',
        'interval_days': 0, // invalid CHECK
        'weekdays_mask': 0,
        'anchor_date': '2026-01-01',
        'start_date': '2026-01-01',
        'dose_times_json': '["09:00"]',
        'created_at_ms': 1,
        'updated_at_ms': 1,
      }),
      throwsA(isA<DatabaseException>()),
    );

    await repo.upsertMedicine(makeMed('m1'));
    await repo.upsertOverrides(<DayOverride>[
      DayOverride(
        id: 'o1',
        medicineId: 'm1',
        overrideDate: DateKey(2026, 1, 3),
        overrideType: DayOverrideType.skipDay,
        createdAtMs: 1000,
      ),
    ]);
    await repo.upsertLog(
      DoseLog(
        id: 'l1',
        medicineId: 'm1',
        scheduledDate: DateKey(2026, 1, 1),
        scheduledTime: TimeOfDayKey(9, 0),
        status: DoseLogStatus.taken,
        actionAtMs: 2000,
      ),
    );

    await repo.softDeleteMedicine('m1', 5000);
    expect(await repo.getMedicines(), isEmpty);
    expect((await repo.getMedicines(includeDeleted: true)).length, 1);
    expect((await repo.getAllLogs()).length, 1); // preserved on soft-delete!

    await repo.restoreMedicine('m1', 6000);
    expect((await repo.getMedicines()).length, 1);

    await repo.hardDeleteMedicine('m1');
    expect(await repo.getAllOverrides(), isEmpty); // cascaded!
    expect(await repo.getAllLogs(), isEmpty); // cascaded!
  });

  test('deleteOverrideAndPair cleans both linked shiftOut and shiftIn rows', () async {
    await repo.upsertMedicine(makeMed('m1'));
    await repo.upsertOverrides(<DayOverride>[
      DayOverride(
        id: 'out1',
        medicineId: 'm1',
        overrideDate: DateKey(2026, 1, 3),
        timeKey: TimeOfDayKey(9, 0),
        overrideType: DayOverrideType.shiftOut,
        pairedOverrideId: 'in1',
        linkedDate: DateKey(2026, 1, 4),
        createdAtMs: 1000,
      ),
      DayOverride(
        id: 'in1',
        medicineId: 'm1',
        overrideDate: DateKey(2026, 1, 4),
        timeKey: TimeOfDayKey(9, 0),
        overrideType: DayOverrideType.shiftIn,
        pairedOverrideId: 'out1',
        linkedDate: DateKey(2026, 1, 3),
        createdAtMs: 1000,
      ),
    ]);
    await repo.deleteOverrideAndPair('out1');
    expect(await repo.getAllOverrides(), isEmpty);
  });

  test('upsertLog respects action_at_ms precedence (stale write never overwrites newer)', () async {
    await repo.upsertMedicine(makeMed('m1'));
    await repo.upsertLog(
      DoseLog(
        id: 'l-new',
        medicineId: 'm1',
        scheduledDate: DateKey(2026, 1, 1),
        scheduledTime: TimeOfDayKey(9, 0),
        status: DoseLogStatus.undone,
        actionAtMs: 5000,
      ),
    );
    await repo.upsertLog(
      DoseLog(
        id: 'l-stale',
        medicineId: 'm1',
        scheduledDate: DateKey(2026, 1, 1),
        scheduledTime: TimeOfDayKey(9, 0),
        status: DoseLogStatus.taken,
        actionAtMs: 3000,
      ),
    );
    final stored = await repo.getLogForInstance('m1', DateKey(2026, 1, 1), '09:00');
    expect(stored?.status, DoseLogStatus.undone);
    expect(stored?.actionAtMs, 5000);
  });

  test('handles 1,825 logs across 365 days and 5 medicines swiftly', () async {
    final meds = List<Medicine>.generate(5, (i) => makeMed('m$i'));
    for (final m in meds) {
      await repo.upsertMedicine(m);
    }
    final batch = <DoseLog>[];
    for (var d = 0; d < 365; d++) {
      final dk = DateKey(2026, 1, 1).addDays(d);
      for (var i = 0; i < 5; i++) {
        batch.add(
          DoseLog(
            id: 'log_${i}_$d',
            medicineId: 'm$i',
            scheduledDate: dk,
            scheduledTime: TimeOfDayKey(9, 0),
            status: d.isEven ? DoseLogStatus.taken : DoseLogStatus.skipped,
            actionAtMs: dk.toLocalDateTime(hour: 9).millisecondsSinceEpoch,
          ),
        );
      }
    }
    await repo.upsertLogsBatch(batch);
    final jan = await repo.getLogsInRange(DateKey(2026, 1, 1), DateKey(2026, 1, 31));
    expect(jan.length, 31 * 5);

    await repo.saveSettings(const AppSettings(weekStartDay: WeekStartDay.monday));
    expect((await repo.getSettings()).weekStartDay, WeekStartDay.monday);
  });
}
