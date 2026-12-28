import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_reminder/core/time/clock.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/data/backup/backup_service.dart';
import 'package:medicine_reminder/data/media/photo_store.dart';
import 'package:medicine_reminder/domain/engine/notification_planner.dart';
import 'package:medicine_reminder/domain/models/app_settings.dart';
import 'package:medicine_reminder/domain/models/day_override.dart';
import 'package:medicine_reminder/domain/models/dose_log.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';
import 'package:medicine_reminder/l10n/app_strings.dart';
import 'package:medicine_reminder/platform/native_bridge.dart';
import 'package:medicine_reminder/platform/notification_service.dart';
import 'package:medicine_reminder/state/app_controller.dart';
import '../helpers/in_memory_repository.dart';

void main() {
  group('AppL10n native Bangladeshi Bengali completeness', () {
    test('every native widget/alarm string exists and is non-empty in both en and bn', () {
      final enMap = AppL10n.en.nativeWidgetStrings();
      final bnMap = AppL10n.bn.nativeWidgetStrings();
      expect(bnMap.keys.toSet(), enMap.keys.toSet());
      for (final key in enMap.keys) {
        expect(enMap[key]!.trim(), isNotEmpty, reason: 'Empty en key: $key');
        expect(bnMap[key]!.trim(), isNotEmpty, reason: 'Empty bn key: $key');
      }
    });

    test('Bengali dates, counts, and cadences keep English digits 0-9', () {
      const bn = AppL10n.bn;
      final d = DateKey(2026, 12, 25);
      expect(bn.fullDate(d), contains('25'));
      expect(bn.fullDate(d), contains('2026'));
      expect(bn.fullDate(d), contains('শুক্রবার'));
      expect(bn.fullDate(d), contains('ডিসেম্বর'));
      expect(bn.remainingDoses(2, 3), contains('2'));
      expect(bn.remainingDoses(2, 3), contains('3'));
      expect(bn.appName, 'Medicine Reminder');
      expect(AppL10n.en.appName, 'Medicine Reminder');
      expect(bn.tomorrowTake(1), 'কালকে 1টি ওষুধ খেতে হবে');
      expect(bn.tomorrowRest(), 'কালকে কোনো ওষুধ নেই');
      expect(bn.takenAt('11:51 AM'), '11:51 AM এ খাওয়া হয়েছে');
      expect(bn.snoozeMinutes(15), '15 মি. পরে');
      expect(bn.snoozedUntil('11:51 AM'), '11:51 AM এ আবার মনে করানো হবে');
      expect(bn.snoozed, 'একটু পরে');
      expect(bn.upcoming, 'এখনো সময় হয়নি');
      expect(bn.pendingWaiting(1), 'এখনো 1টি ওষুধ খাওয়া হয়নি।');
      expect(bn.holdToSkip, 'আজকে বাদ দিন');
      expect(bn.editMedicine, 'এডিট করুন');
      expect(bn.toastSkipped('CAPSOLE'), 'CAPSOLE বাদ দেওয়া হয়েছে');
      expect(bn.nativeWidgetStrings()['alarmPreviewHeader'], 'অ্যালার্ম প্রিভিউ');
      expect(bn.nativeWidgetStrings()['restDayRow'], 'আজ কোনো ওষুধ নেই');
      expect(bn.nativeWidgetStrings()['notifSnoozeFmt'], '{min} মি. পরে');
      expect(bn.appVersionFooter('1.0.0', '2001'), 'অ্যাপ ভার্সন 1.0.0 (2001)');
      expect(AppL10n.en.appVersionFooter('1.0.0', '2001'), 'App Version 1.0.0 (2001)');
      final everyOther = Medicine(
        id: 'gap1',
        name: 'A',
        recurrenceType: RecurrenceType.everyNDays,
        intervalDays: 2,
        anchorDate: d,
        startDate: d,
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        createdAtMs: 1,
        updatedAtMs: 1,
      );
      expect(everyOther.gapDays, 1);
      expect(bn.cadenceLabel(everyOther), '1 দিন পর পর');
      expect(bn.cadenceLabel(everyOther.copyWith(intervalDays: 3)), '2 দিন পর পর');
      expect(bn.cadenceLabel(everyOther.copyWith(intervalDays: 1)), 'প্রতিদিন');
    });

    test('all meal timings, pill shapes, weekdays, and week headers localize cleanly', () {
      for (final meal in MealTiming.values) {
        expect(AppL10n.bn.mealLabel(meal), isNotEmpty);
        expect(AppL10n.en.mealLabel(meal), isNotEmpty);
      }
      for (final shape in PillShape.values) {
        expect(AppL10n.bn.pillShapeLabel(shape), isNotEmpty);
      }
      expect(AppL10n.bn.weekHeaders(WeekStartDay.saturday).first, 'শনি');
      expect(AppL10n.bn.weekHeaders(WeekStartDay.sunday).first, 'রবি');
      expect(AppL10n.bn.weekHeaders(WeekStartDay.monday).first, 'সোম');
    });

    test('NotificationPlanner generates natural Bangladeshi Bengali alerts with zero rest-day pings', () {
      final med = Medicine(
        id: 'bn-1',
        name: 'ভিটামিন',
        dosageLabel: '1 tablet',
        mealTiming: MealTiming.afterBreakfast,
        recurrenceType: RecurrenceType.everyNDays,
        intervalDays: 2,
        anchorDate: DateKey(2026, 12, 25),
        startDate: DateKey(2026, 12, 25),
        doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
        createdAtMs: 1000,
        updatedAtMs: 1000,
      );
      final plan = NotificationPlanner.buildPlan(
        medicines: <Medicine>[med],
        overrides: const <DayOverride>[],
        logs: const <DoseLog>[],
        now: DateTime(2026, 12, 25, 8, 0),
        horizonDays: 4,
        localeCode: 'bn',
      );
      expect(plan.triggers.where((t) => t.dateIso == '2026-12-26'), isEmpty);
      final primary = plan.triggers.first;
      expect(primary.title, contains('খাওয়ার সময় হয়েছে'));
      expect(primary.body, contains('সকালের নাস্তার পরে'));
    });
  });

  group('Production hardening: AppController immediate notify, backup locale & PhotoStore GC', () {
    test('AppController notifies UI immediately on mutation and preserves locale across backup', () async {
      final repo = InMemoryMedicineRepository();
      final ctrl = AppController(
        repository: repo,
        clock: FakeClock(DateTime(2026, 12, 25, 9, 0)),
        nativeBridge: NoopNativeBridge(),
        notificationService: NoopNotificationService(),
        enableAutoBackup: false,
      );
      await ctrl.initialize();

      var notifications = 0;
      ctrl.addListener(() => notifications++);
      await ctrl.updateSettings(const AppSettings(localeCode: 'bn', themeMode: 'dark'));
      expect(ctrl.l10n.isBangla, isTrue);
      expect(ctrl.settings.isDarkMode, isTrue);
      expect(notifications, greaterThanOrEqualTo(1));

      final svc = BackupService(repository: repo);
      final (medrBytes, _) = await svc.createMedrArchive(exportedAtMs: 5000);
      final parsed = svc.parseAndVerifyMedr(
        filename: 'settings_test.medr',
        archiveBytes: medrBytes,
      );
      expect(parsed.isOk, isTrue);
      expect(parsed.valueOrNull!.payload.settings.localeCode, 'bn');
      expect(parsed.valueOrNull!.payload.settings.themeMode, 'dark');
      expect(AppSettings.fromJson(const <String, Object?>{}).themeMode, 'light');
      expect(AppSettings.fromJson(const <String, Object?>{'themeMode': 'invalid'}).themeMode, 'light');
    });

    test('PhotoStore.pruneOrphanPhotos deletes unreferenced files and protects active/archived photos', () async {
      final dir = await Directory.systemTemp.createTemp('mr_gc_test_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final store = PhotoStore(dir);
      final keepName = await store.savePhotoBytes(
        Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4]),
      );
      final orphanName = await store.savePhotoBytes(
        Uint8List.fromList(<int>[0xFF, 0xD8, 0xFF, 0xE0, 4, 5, 6, 7]),
      );

      final removed = await store.pruneOrphanPhotos(
        <String?>[keepName],
        graceWindow: Duration.zero,
      );
      expect(removed, 1);
      expect(await store.readPhotoBytes(keepName), isNotNull);
      expect(await store.readPhotoBytes(orphanName), isNull);
    });
  });
}
