import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_reminder/core/result/app_result.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/data/backup/backup_service.dart';
import 'package:medicine_reminder/data/media/photo_store.dart';
import 'package:medicine_reminder/domain/models/app_settings.dart';
import 'package:medicine_reminder/domain/models/day_override.dart';
import 'package:medicine_reminder/domain/models/dose_log.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';
import '../../helpers/in_memory_repository.dart';

void main() {
  late Directory tempDir;
  late PhotoStore photoStore;
  late InMemoryMedicineRepository repo;
  late BackupService service;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mr_backup_test_');
    photoStore = PhotoStore(Directory('${tempDir.path}/photos'));
    repo = InMemoryMedicineRepository();
    service = BackupService(repository: repo, photoStore: photoStore);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('round-trips medicines, overrides, logs, settings, and embedded photo thumbnails', () async {
    final photoBytes = Uint8List.fromList(List<int>.generate(64, (i) => i));
    final photoName = await photoStore.savePhotoBytes(photoBytes, ext: 'jpg');

    final med = Medicine(
      id: 'm1',
      name: 'Calcium',
      dosageLabel: '1 tab',
      photoRelPath: photoName,
      recurrenceType: RecurrenceType.everyNDays,
      intervalDays: 2,
      anchorDate: DateKey(2026, 12, 25),
      startDate: DateKey(2026, 12, 25),
      doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
      createdAtMs: 1000,
      updatedAtMs: 2000,
    );
    await repo.upsertMedicine(med);
    await repo.upsertOverrides(<DayOverride>[
      DayOverride(
        id: 'o1',
        medicineId: 'm1',
        overrideDate: DateKey(2026, 12, 27),
        overrideType: DayOverrideType.skipDay,
        createdAtMs: 3000,
      ),
    ]);
    await repo.upsertLog(
      DoseLog(
        id: 'l1',
        medicineId: 'm1',
        scheduledDate: DateKey(2026, 12, 25),
        scheduledTime: TimeOfDayKey(9, 0),
        status: DoseLogStatus.taken,
        actionAtMs: 4000,
      ),
    );
    await repo.saveSettings(const AppSettings(weekStartDay: WeekStartDay.sunday));

    final (json, _) = await service.createBackupJson(exportedAtMs: 5000);
    final parsed = service.parseAndVerify(json);
    expect(parsed.isOk, isTrue);

    // Simulate clean reinstall into brand-new repository + photo dir.
    final freshRepo = InMemoryMedicineRepository();
    final freshPhotos = PhotoStore(Directory('${tempDir.path}/fresh_photos'));
    final freshService = BackupService(repository: freshRepo, photoStore: freshPhotos);
    final rollback = File('${tempDir.path}/rollback.json');

    final applied = await freshService.applyRestore(
      parsed.valueOrNull!,
      safetyRollbackFile: rollback,
      nowMs: 6000,
    );
    expect(applied.isOk, isTrue);
    expect(await rollback.exists(), isTrue);
    expect((await freshRepo.getMedicines()).length, 1);
    expect((await freshRepo.getAllOverrides()).length, 1);
    expect((await freshRepo.getAllLogs()).length, 1);
    expect((await freshRepo.getSettings()).weekStartDay, WeekStartDay.sunday);
    expect(await freshPhotos.readPhotoBytes(photoName), photoBytes);
  });

  test('rejects tampered SHA-256, corrupt JSON, wrong format, and future schemaVersion', () async {
    final (validJson, _) = await service.createBackupJson(exportedAtMs: 1000);

    expect(service.parseAndVerify('').errorOrNull?.code, AppErrorCode.backupCorrupt);
    expect(service.parseAndVerify('{bad').errorOrNull?.code, AppErrorCode.backupCorrupt);

    final tampered = jsonDecode(validJson) as Map<String, Object?>;
    tampered['payload'] = <String, Object?>{
      ...(tampered['payload']! as Map<Object?, Object?>).cast<String, Object?>(),
      'medicines': <Object?>[
        <String, Object?>{'evil': true},
      ],
    };
    expect(
      service.parseAndVerify(jsonEncode(tampered)).errorOrNull?.code,
      AppErrorCode.backupChecksumMismatch,
    );

    final wrongFmt = jsonDecode(validJson) as Map<String, Object?>;
    wrongFmt['format'] = 'com.other.app';
    expect(
      service.parseAndVerify(jsonEncode(wrongFmt)).errorOrNull?.code,
      AppErrorCode.backupCorrupt,
    );

    final futureVer = jsonDecode(validJson) as Map<String, Object?>;
    futureVer['schemaVersion'] = 999;
    expect(
      service.parseAndVerify(jsonEncode(futureVer)).errorOrNull?.code,
      AppErrorCode.backupUnsupportedVersion,
    );
  });
}
