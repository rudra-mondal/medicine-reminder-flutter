import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:medicine_reminder/core/time/clock.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/data/backup/backup_service.dart';
import 'package:medicine_reminder/domain/engine/report_exporter.dart';
import 'package:medicine_reminder/domain/models/app_settings.dart';
import 'package:medicine_reminder/domain/models/backup_envelope.dart';
import 'package:medicine_reminder/domain/models/day_override.dart';
import 'package:medicine_reminder/domain/models/dose_log.dart';
import 'package:medicine_reminder/domain/models/dose_slot.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';
import 'package:medicine_reminder/l10n/app_strings.dart';
import 'package:medicine_reminder/platform/native_bridge.dart';
import 'package:medicine_reminder/platform/notification_service.dart';
import 'package:medicine_reminder/state/app_controller.dart';
import 'package:medicine_reminder/ui/medicines/medicine_editor_screen.dart';
import 'package:medicine_reminder/ui/settings/phone_setup_checklist.dart';
import '../helpers/in_memory_repository.dart';

Medicine _med({
  String id = 'm1',
  String name = 'Vitamin',
  List<TimeOfDayKey>? times,
}) =>
    Medicine(
      id: id,
      name: name,
      dosageLabel: '1 tablet',
      recurrenceType: RecurrenceType.everyNDays,
      intervalDays: 2,
      anchorDate: DateKey(2026, 12, 25),
      startDate: DateKey(2026, 12, 25),
      doseTimes: times ?? <TimeOfDayKey>[TimeOfDayKey(10, 26)],
      createdAtMs: 1000,
      updatedAtMs: 1000,
    );

void main() {
  group('Mid-day dose-time edit preservation', () {
    test('1-to-1 time edit preserves today Taken status and skips duplicate double-dosing', () async {
      final repo = InMemoryMedicineRepository();
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 25, 10, 30)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      await ctrl.initialize();
      final original = _med();
      await ctrl.saveMedicine(original);
      await ctrl.logDoseAction(
        medicine: original,
        date: ctrl.today,
        time: TimeOfDayKey(10, 26),
        status: DoseLogStatus.taken,
        source: DoseActionSource.app,
      );
      expect(ctrl.summaryForDate(ctrl.today).status, DayStatus.allTaken);

      final edited = original.copyWith(
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(10, 35)],
      );
      final migrated = await ctrl.saveMedicine(edited);
      expect(migrated, isTrue);
      expect(ctrl.summaryForDate(ctrl.today).status, DayStatus.allTaken);
      expect(ctrl.summaryForDate(ctrl.today).doses.first.time, TimeOfDayKey(10, 35));
    });

    test('multi-slot edit migrates only the changed slot and leaves unchanged slot intact', () async {
      final repo = InMemoryMedicineRepository();
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 25, 9, 5)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      await ctrl.initialize();
      final med = _med(times: <TimeOfDayKey>[TimeOfDayKey(9, 0), TimeOfDayKey(21, 0)]);
      await ctrl.saveMedicine(med);
      await ctrl.logDoseAction(
        medicine: med,
        date: ctrl.today,
        time: TimeOfDayKey(9, 0),
        status: DoseLogStatus.taken,
        source: DoseActionSource.app,
      );

      final edited = med.copyWith(
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 30), TimeOfDayKey(21, 0)],
      );
      final migrated = await ctrl.saveMedicine(edited);
      expect(migrated, isTrue);
      final doses = ctrl.summaryForDate(ctrl.today).doses;
      expect(doses.first.time, TimeOfDayKey(9, 30));
      expect(doses.first.state, DoseState.taken);
      expect(doses.last.time, TimeOfDayKey(21, 0));
      expect(doses.last.state, DoseState.upcoming);
    });

    test('adding an extra slot without removing existing returns false', () async {
      final repo = InMemoryMedicineRepository();
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 25, 9, 5)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      await ctrl.initialize();
      final med = _med();
      await ctrl.saveMedicine(med);
      final migrated = await ctrl.saveMedicine(
        med.copyWith(
          doseTimes: <TimeOfDayKey>[TimeOfDayKey(10, 26), TimeOfDayKey(22, 0)],
        ),
      );
      expect(migrated, isFalse);
    });
  });

  group('Auto-backup debounce & backup hardening', () {
    test('coalesces 3 rapid mutations into 1 disk write', () async {
      final bridge = NoopNativeBridge();
      final ctrl = AppController(
        repository: InMemoryMedicineRepository(),
        clock: FakeClock(DateTime(2026, 12, 25, 9, 0)),
        nativeBridge: bridge,
        notificationService: NoopNotificationService(),
        enableAutoBackup: true,
        autoBackupDebounce: const Duration(milliseconds: 60),
      );
      addTearDown(ctrl.dispose);
      await ctrl.initialize();

      await ctrl.saveMedicine(_med(id: 'm1', name: 'A'));
      await ctrl.saveMedicine(_med(id: 'm2', name: 'B'));
      await ctrl.saveMedicine(_med(id: 'm3', name: 'C'));
      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(bridge.savedDocuments, <String>['MedicineReminder/backups/backup_latest.medr']);
      expect(
        bridge.savedBinaryDocuments['MedicineReminder/backups/backup_latest.medr']?.sublist(0, 4),
        <int>[0x50, 0x4B, 0x03, 0x04],
      );
    });

    test('BackupService rejects empty IDs and deduplicates duplicate valid medicine IDs', () {
      final emptyDataBytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'medicines': <Object?>[_med(id: '', name: 'Empty').toJson()],
            'overrides': const <Object?>[],
            'doseLogs': const <Object?>[],
            'settings': const AppSettings().toJson(),
          }),
        ),
      );
      final emptyManifest = Uint8List.fromList(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'format': BackupEnvelope.currentFormat,
            'schemaVersion': BackupEnvelope.currentSchemaVersion,
            'dataSha256': sha256.convert(emptyDataBytes).toString(),
            'photoSha256s': const <String, String>{},
          }),
        ),
      );
      final emptyMedr = ZipEncoder().encodeBytes(
        Archive()
          ..addFile(ArchiveFile.bytes('manifest.json', emptyManifest))
          ..addFile(ArchiveFile.bytes('data.json', emptyDataBytes)),
      );
      final svc = BackupService(repository: InMemoryMedicineRepository());
      expect(
        svc.parseAndVerifyMedr(filename: 'empty.medr', archiveBytes: emptyMedr).isErr,
        isTrue,
      );

      final dataBytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'medicines': <Object?>[
              _med(id: 'dup', name: 'First').toJson(),
              _med(id: 'dup', name: 'Second').toJson(),
            ],
            'overrides': const <Object?>[],
            'doseLogs': const <Object?>[],
            'settings': const AppSettings().toJson(),
          }),
        ),
      );
      final manifestBytes = Uint8List.fromList(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'format': BackupEnvelope.currentFormat,
            'schemaVersion': BackupEnvelope.currentSchemaVersion,
            'dataSha256': sha256.convert(dataBytes).toString(),
            'photoSha256s': const <String, String>{},
          }),
        ),
      );
      final archive = Archive()
        ..addFile(ArchiveFile.bytes('manifest.json', manifestBytes))
        ..addFile(ArchiveFile.bytes('data.json', dataBytes));
      final medrBytes = ZipEncoder().encodeBytes(archive, level: DeflateLevel.bestCompression);
      final parsed = svc.parseAndVerifyMedr(
        filename: 'dedup.medr',
        archiveBytes: medrBytes,
      );
      expect(parsed.isOk, isTrue);
      expect(parsed.valueOrNull!.payload.medicines.length, 1);
      expect(parsed.valueOrNull!.payload.medicines.first.name, 'First');
    });
  });

  group('Multi-vendor Bangladesh guides & Bengali report', () {
    test('resolves tailored guides for every popular Bangladesh brand in en & bn', () {
      const brands = <String>[
        'TECNO',
        'Infinix',
        'itel',
        'Xiaomi',
        'Redmi',
        'POCO',
        'realme',
        'OPPO',
        'OnePlus',
        'samsung',
        'vivo',
        'iQOO',
        'Walton',
        'Symphony',
      ];
      for (final b in brands) {
        final en = PhoneSetupChecklistScreen.resolveVendorGuide(b, AppL10n.en);
        final bn = PhoneSetupChecklistScreen.resolveVendorGuide(b, AppL10n.bn);
        expect(en.step4Title, isNotEmpty);
        expect(bn.step4Title, isNotEmpty);
      }
      expect(
        PhoneSetupChecklistScreen.resolveVendorGuide('TECNO', AppL10n.en).brandLabel,
        contains('Tecno'),
      );
      expect(
        PhoneSetupChecklistScreen.resolveVendorGuide('Xiaomi', AppL10n.en).brandLabel,
        contains('Xiaomi'),
      );
      expect(
        PhoneSetupChecklistScreen.resolveVendorGuide('samsung', AppL10n.en).brandLabel,
        contains('Samsung'),
      );
      expect(
        PhoneSetupChecklistScreen.resolveVendorGuide('vivo', AppL10n.en).brandLabel,
        contains('Vivo'),
      );
      expect(
        PhoneSetupChecklistScreen.resolveVendorGuide('realme', AppL10n.en).brandLabel,
        contains('Realme'),
      );
    });

    test('ReportExporter produces warm Bengali text keeping English digits', () {
      final med = _med(id: 'm1', name: 'ভিটামিন');
      final bnTxt = ReportExporter.buildPlainText(
        start: DateKey(2026, 12, 25),
        end: DateKey(2026, 12, 25),
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: <DoseLog>[
          DoseLog(
            id: 'l1',
            medicineId: 'm1',
            scheduledDate: DateKey(2026, 12, 25),
            scheduledTime: TimeOfDayKey(10, 26),
            status: DoseLogStatus.taken,
            actionAtMs: DateTime(2026, 12, 25, 10, 30).millisecondsSinceEpoch,
          ),
        ],
        now: DateTime(2026, 12, 25, 11, 0),
        localeCode: 'bn',
      );
      expect(bnTxt, contains('Medicine Reminder'));
      expect(bnTxt, isNot(contains('ওষুধ রিমাইন্ডার')));
      expect(bnTxt, contains('খাওয়া হয়েছে'));
      expect(bnTxt, contains('ডিসে'));
      expect(bnTxt, contains('100%'));
    });
  });

  group('Bengali MedicineEditorScreen & Android 14+ Checklist widgets', () {
    testWidgets('MedicineEditorScreen renders full Bengali headings without overflow on 360x806', (tester) async {
      tester.view.physicalSize = const Size(360, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = InMemoryMedicineRepository();
      await repo.saveSettings(const AppSettings(localeCode: 'bn'));
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 25, 9, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      await ctrl.initialize();

      await tester.pumpWidget(
        MaterialApp(
          home: MedicineEditorScreen(controller: ctrl, isNew: true),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('ধাপ 1/5'), findsOneWidget);
      expect(find.text('এটি কী ধরনের ওষুধ?'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'ভিটামিন');
      await tester.tap(find.text('পরের ধাপ'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ধাপ 2/5'), findsOneWidget);
    });

    testWidgets('দিন পর পর counter shows gap days (1 = alternate day) without colliding with প্রতিদিন', (tester) async {
      tester.view.physicalSize = const Size(360, 806);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final repo = InMemoryMedicineRepository();
      await repo.saveSettings(const AppSettings(localeCode: 'bn'));
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 25, 9, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      await ctrl.initialize();

      await tester.pumpWidget(
        MaterialApp(
          home: MedicineEditorScreen(
            key: const ValueKey<String>('gap-test'),
            controller: ctrl,
            isNew: false,
            initialMedicine: _med().copyWith(intervalDays: 2),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Jump straight to Step 2 (editing existing medicine allows tapping any step pill).
      await tester.enterText(find.byType(TextField).first, 'ভিটামিন');
      await tester.tap(find.text('পরের ধাপ'));
      await tester.pumpAndSettle();

      expect(find.text('1 দিন পর পর'), findsWidgets);
      final addBtn = find.byIcon(LucideIcons.plus).first;
      await tester.tap(addBtn);
      await tester.pumpAndSettle();
      expect(find.text('2 দিন পর পর'), findsWidgets);

      // Legacy everyNDays + intervalDays=1 normalizes automatically to প্রতিদিন (never collides).
      await tester.pumpWidget(
        MaterialApp(
          home: MedicineEditorScreen(
            key: const ValueKey<String>('legacy-daily'),
            controller: ctrl,
            isNew: false,
            initialMedicine: _med().copyWith(intervalDays: 1),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('পরের ধাপ'));
      await tester.pumpAndSettle();
      final dailyChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'প্রতিদিন'),
      );
      expect(dailyChip.selected, isTrue);
    });
  });
}
