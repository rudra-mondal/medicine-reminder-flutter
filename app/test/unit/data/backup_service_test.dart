import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_reminder/core/result/app_result.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/data/backup/backup_service.dart';
import 'package:medicine_reminder/data/media/photo_store.dart';
import 'package:medicine_reminder/domain/models/app_settings.dart';
import 'package:medicine_reminder/domain/models/backup_envelope.dart';
import 'package:medicine_reminder/domain/models/day_override.dart';
import 'package:medicine_reminder/domain/models/dose_log.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';
import '../../helpers/in_memory_repository.dart';

Uint8List _zipEntries(Map<String, List<int>> entries) {
  final archive = Archive();
  for (final e in entries.entries) {
    archive.addFile(ArchiveFile.bytes(e.key, e.value));
  }
  return ZipEncoder().encodeBytes(archive, level: DeflateLevel.bestCompression);
}

void main() {
  late Directory tempDir;
  late PhotoStore photoStore;
  late InMemoryMedicineRepository repo;
  late BackupService service;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('mr_medr_test_');
    photoStore = PhotoStore(Directory('${tempDir.path}/photos'));
    repo = InMemoryMedicineRepository();
    service = BackupService(repository: repo, photoStore: photoStore);
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('round-trips medicines, overrides, logs, dark/bn settings & raw binary thumbnails in .medr', () async {
    // 10 KB valid JPEG-header binary thumbnail bytes
    final photoBytes = Uint8List.fromList(
      <int>[0xFF, 0xD8, 0xFF, 0xE0, ...List<int>.generate(10236, (i) => (i * 37) & 0xFF)],
    );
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
    await repo.upsertLogsBatch(
      List<DoseLog>.generate(
        60,
        (i) => DoseLog(
          id: 'l$i',
          medicineId: 'm1',
          scheduledDate: DateKey(2026, 10, 1).addDays(i),
          scheduledTime: TimeOfDayKey(9, 0),
          status: DoseLogStatus.taken,
          actionAtMs: 4000 + i,
        ),
      ),
    );
    await repo.saveSettings(
      const AppSettings(
        weekStartDay: WeekStartDay.sunday,
        localeCode: 'bn',
        themeMode: 'dark',
      ),
    );

    final (archiveBytes, env) = await service.createMedrArchive(
      exportedAtMs: 5000,
      appVersion: '1.0.0',
    );
    expect(env.format, BackupEnvelope.currentFormat);
    expect(env.schemaVersion, BackupEnvelope.currentSchemaVersion);

    // Inspect archive internals: zero base64 inside data.json, raw photo bytes stored under photos/.
    final rawZip = ZipDecoder().decodeBytes(archiveBytes, verify: true);
    final dataEntry = rawZip.files.firstWhere((f) => f.name == 'data.json');
    final dataText = utf8.decode(dataEntry.content);
    expect(dataText, isNot(contains('photosBase64')));
    final photoEntry = rawZip.files.firstWhere((f) => f.name == 'photos/$photoName');
    expect(photoEntry.compression, CompressionType.none);
    expect(photoEntry.content, photoBytes);

    // Strictly smaller than an old uncompressed base64 JSON export!
    final legacyEquivalentBytes = utf8.encode(
      jsonEncode(<String, Object?>{
        'payload': jsonDecode(dataText),
        'photosBase64': <String, String>{photoName: base64Encode(photoBytes)},
      }),
    ).length;
    expect(archiveBytes.length, lessThan(legacyEquivalentBytes));

    final parsed = service.parseAndVerifyMedr(
      filename: 'backup_latest.medr',
      archiveBytes: archiveBytes,
    );
    expect(parsed.isOk, isTrue);

    // Simulate reinstall into a fresh repo that has a stale orphan photo we expect pruned.
    final freshRepo = InMemoryMedicineRepository();
    final freshPhotos = PhotoStore(Directory('${tempDir.path}/fresh_photos'));
    final stalePhoto = await freshPhotos.savePhotoBytes(
      Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 9, 9, 9, 9]),
    );
    final freshService = BackupService(repository: freshRepo, photoStore: freshPhotos);
    final rollback = File('${tempDir.path}/pre_restore_rollback.medr');

    final applied = await freshService.applyRestore(
      parsed.valueOrNull!,
      safetyRollbackFile: rollback,
      nowMs: 6000,
    );
    expect(applied.isOk, isTrue);
    expect(await rollback.exists(), isTrue);
    expect((await rollback.readAsBytes()).sublist(0, 4), <int>[0x50, 0x4B, 0x03, 0x04]);
    expect((await freshRepo.getMedicines()).length, 1);
    expect((await freshRepo.getAllOverrides()).length, 1);
    expect((await freshRepo.getAllLogs()).length, 60);
    final restoredSettings = await freshRepo.getSettings();
    expect(restoredSettings.weekStartDay, WeekStartDay.sunday);
    expect(restoredSettings.localeCode, 'bn');
    expect(restoredSettings.themeMode, 'dark');
    expect(await freshPhotos.readPhotoBytes(photoName), photoBytes);
    expect(await freshPhotos.readPhotoBytes(stalePhoto), isNull);
  });

  test('strictly rejects wrong extensions, non-ZIP, missing entries & future schemaVersion', () async {
    final (validBytes, _) = await service.createMedrArchive(exportedAtMs: 1000);

    for (final badName in <String>['backup.json', 'backup.zip', 'notes.txt', '.medr', '']) {
      expect(
        service.parseAndVerifyMedr(filename: badName, archiveBytes: validBytes).errorOrNull?.code,
        AppErrorCode.backupInvalidExtension,
        reason: 'Should reject extension: $badName',
      );
    }

    expect(
      service.parseAndVerifyMedr(filename: 'a.medr', archiveBytes: Uint8List(0)).errorOrNull?.code,
      AppErrorCode.backupCorrupt,
    );
    expect(
      service.parseAndVerifyMedr(
        filename: 'a.medr',
        archiveBytes: Uint8List.fromList(utf8.encode('{"not":"a zip"}')),
      ).errorOrNull?.code,
      AppErrorCode.backupCorrupt,
    );

    final missingData = _zipEntries(<String, List<int>>{
      'manifest.json': utf8.encode('{}'),
    });
    expect(
      service.parseAndVerifyMedr(filename: 'a.medr', archiveBytes: missingData).errorOrNull?.code,
      AppErrorCode.backupCorrupt,
    );

    final emptyData = utf8.encode('{"medicines":[],"overrides":[],"doseLogs":[],"settings":{}}');
    final futureManifest = utf8.encode(
      jsonEncode(<String, Object?>{
        'format': BackupEnvelope.currentFormat,
        'schemaVersion': 99,
        'dataSha256': sha256.convert(emptyData).toString(),
        'photoSha256s': const <String, String>{},
      }),
    );
    final futureZip = _zipEntries(<String, List<int>>{
      'manifest.json': futureManifest,
      'data.json': emptyData,
    });
    expect(
      service.parseAndVerifyMedr(filename: 'future.medr', archiveBytes: futureZip).errorOrNull?.code,
      AppErrorCode.backupUnsupportedVersion,
    );
  });

  test('detects tampered data.json, tampered photo bytes & extra unlisted photo files', () async {
    final photo = Uint8List.fromList(
      <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, ...List<int>.generate(24, (i) => i + 1)],
    );
    final photoName = await photoStore.savePhotoBytes(photo, ext: 'png');
    await repo.upsertMedicine(
      Medicine(
        id: 'm1',
        name: 'VitD',
        photoRelPath: photoName,
        recurrenceType: RecurrenceType.daily,
        anchorDate: DateKey(2026, 12, 25),
        startDate: DateKey(2026, 12, 25),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        createdAtMs: 1,
        updatedAtMs: 1,
      ),
    );
    final (validBytes, _) = await service.createMedrArchive(exportedAtMs: 2000);
    final orig = ZipDecoder().decodeBytes(validBytes, verify: true);
    final manifest = orig.files.firstWhere((f) => f.name == 'manifest.json').content;
    final data = orig.files.firstWhere((f) => f.name == 'data.json').content;
    final pic = orig.files.firstWhere((f) => f.name == 'photos/$photoName').content;

    // Tamper data.json
    final badDataZip = _zipEntries(<String, List<int>>{
      'manifest.json': manifest,
      'data.json': utf8.encode('${utf8.decode(data)} '),
      'photos/$photoName': pic,
    });
    expect(
      service.parseAndVerifyMedr(filename: 't.medr', archiveBytes: badDataZip).errorOrNull?.code,
      AppErrorCode.backupChecksumMismatch,
    );

    // Tamper photo byte
    final badPic = Uint8List.fromList(pic)..[0] = pic[0] ^ 0xFF;
    final badPicZip = _zipEntries(<String, List<int>>{
      'manifest.json': manifest,
      'data.json': data,
      'photos/$photoName': badPic,
    });
    expect(
      service.parseAndVerifyMedr(filename: 't.medr', archiveBytes: badPicZip).errorOrNull?.code,
      AppErrorCode.backupChecksumMismatch,
    );

    // Unlisted extra file in photos/
    final extraZip = _zipEntries(<String, List<int>>{
      'manifest.json': manifest,
      'data.json': data,
      'photos/$photoName': pic,
      'photos/med_11111111-1111-1111-1111-111111111111.jpg': <int>[1, 2, 3],
    });
    expect(
      service.parseAndVerifyMedr(filename: 't.medr', archiveBytes: extraZip).errorOrNull?.code,
      AppErrorCode.backupChecksumMismatch,
    );
  });

  test('blocks zip-slip traversal paths, unexpected files & oversized thumbnails', () async {
    final dataBytes = utf8.encode('{"medicines":[],"overrides":[],"doseLogs":[],"settings":{}}');
    final manifestBytes = utf8.encode(
      jsonEncode(<String, Object?>{
        'format': BackupEnvelope.currentFormat,
        'schemaVersion': BackupEnvelope.currentSchemaVersion,
        'dataSha256': sha256.convert(dataBytes).toString(),
        'photoSha256s': const <String, String>{},
      }),
    );

    for (final evilPath in <String>[
      '../evil.txt',
      'photos/../../evil.jpg',
      '/etc/passwd',
      'photos/not_allowed.exe',
      'unexpected.txt',
    ]) {
      final zip = _zipEntries(<String, List<int>>{
        'manifest.json': manifestBytes,
        'data.json': dataBytes,
        evilPath: <int>[1, 2, 3],
      });
      expect(
        service.parseAndVerifyMedr(filename: 'evil.medr', archiveBytes: zip).errorOrNull?.code,
        AppErrorCode.backupCorrupt,
        reason: 'Zip-slip/unexpected entry should be blocked: $evilPath',
      );
    }

    // Oversized photo (> 512 KB) rejected by zip-bomb/size cap!
    const bigPhotoName = 'med_22222222-2222-2222-2222-222222222222.jpg';
    final bigPhoto = Uint8List(PhotoStore.maxPhotoBytes + 1);
    final bigManifest = utf8.encode(
      jsonEncode(<String, Object?>{
        'format': BackupEnvelope.currentFormat,
        'schemaVersion': BackupEnvelope.currentSchemaVersion,
        'dataSha256': sha256.convert(dataBytes).toString(),
        'photoSha256s': <String, String>{
          bigPhotoName: sha256.convert(bigPhoto).toString(),
        },
      }),
    );
    final bigZip = _zipEntries(<String, List<int>>{
      'manifest.json': bigManifest,
      'data.json': dataBytes,
      'photos/$bigPhotoName': bigPhoto,
    });
    expect(
      service.parseAndVerifyMedr(filename: 'big.medr', archiveBytes: bigZip).errorOrNull?.code,
      AppErrorCode.backupTooLarge,
    );
  });

  test('clears photoRelPath safely if medicine references a missing thumbnail', () async {
    final dataBytes = utf8.encode(
      jsonEncode(<String, Object?>{
        'medicines': <Object?>[
          Medicine(
            id: 'm1',
            name: 'MissingPic',
            photoRelPath: 'med_33333333-3333-3333-3333-333333333333.jpg',
            recurrenceType: RecurrenceType.daily,
            anchorDate: DateKey(2026, 12, 25),
            startDate: DateKey(2026, 12, 25),
            doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
            createdAtMs: 1,
            updatedAtMs: 1,
          ).toJson(),
        ],
        'overrides': const <Object?>[],
        'doseLogs': const <Object?>[],
        'settings': const AppSettings().toJson(),
      }),
    );
    final manifestBytes = utf8.encode(
      jsonEncode(<String, Object?>{
        'format': BackupEnvelope.currentFormat,
        'schemaVersion': BackupEnvelope.currentSchemaVersion,
        'dataSha256': sha256.convert(dataBytes).toString(),
        'photoSha256s': const <String, String>{},
      }),
    );
    final zip = _zipEntries(<String, List<int>>{
      'manifest.json': manifestBytes,
      'data.json': dataBytes,
    });
    final parsed = service.parseAndVerifyMedr(filename: 'ok.medr', archiveBytes: zip);
    expect(parsed.isOk, isTrue);
    expect(parsed.valueOrNull!.payload.medicines.single.photoRelPath, isNull);
  });
}
