import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:medicine_reminder/app.dart';
import 'package:medicine_reminder/core/time/clock.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/domain/models/app_settings.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';
import 'package:medicine_reminder/l10n/app_strings.dart';
import 'package:medicine_reminder/platform/native_bridge.dart';
import 'package:medicine_reminder/platform/notification_service.dart';
import 'package:medicine_reminder/state/app_controller.dart';
import 'package:medicine_reminder/ui/common/brand_mark.dart';
import 'package:medicine_reminder/ui/common/pill_badge.dart';
import '../helpers/in_memory_repository.dart';

Future<AppController> _makeController({
  DateTime? now,
  List<Medicine> seed = const <Medicine>[],
  bool onboardingCompleted = true,
}) async {
  final repo = InMemoryMedicineRepository();
  if (onboardingCompleted && seed.isEmpty) {
    await repo.saveSettings(const AppSettings(onboardingCompleted: true));
  }
  for (final m in seed) {
    await repo.upsertMedicine(m);
  }
  final ctrl = AppController(
    repository: repo,
    clock: FakeClock(now ?? DateTime(2026, 12, 25, 8, 30)),
    nativeBridge: NoopNativeBridge(),
    notificationService: NoopNotificationService(),
    enableAutoBackup: false,
  );
  await ctrl.initialize();
  return ctrl;
}

Medicine _med(
  String id,
  String name, {
  int colorHex = 0xFF0D7C72,
  int interval = 2,
  DateKey? anchor,
}) =>
    Medicine(
      id: id,
      name: name,
      dosageLabel: '1 tablet',
      colorHex: colorHex,
      recurrenceType: RecurrenceType.everyNDays,
      intervalDays: interval,
      anchorDate: anchor ?? DateKey(2026, 12, 25),
      startDate: anchor ?? DateKey(2026, 12, 25),
      doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
      createdAtMs: 1000,
      updatedAtMs: 1000,
    );

void main() {
  testWidgets('empty state shows Every Other Day quick template without overflow on Tecno Pop 7 width', (tester) async {
    tester.view.physicalSize = const Size(360, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ctrl = await _makeController();
    await tester.pumpWidget(MedicineReminderApp(controller: ctrl));
    await tester.pumpAndSettle();

    expect(find.text('No medicines yet'), findsOneWidget);
    expect(find.text('Start with Every Other Day'), findsOneWidget);
    expect(find.byType(BrandMark), findsOneWidget);
    expect(find.text('Medicine Reminder'), findsOneWidget);
    final namePos = tester.getTopLeft(find.text('Medicine Reminder'));
    final datePos = tester.getTopLeft(find.text('Friday, 25 December 2026'));
    expect(namePos.dy, lessThan(datePos.dy));
    expect(namePos.dx, closeTo(datePos.dx, 0.5));
    expect(find.byIcon(LucideIcons.moon), findsOneWidget);
    expect(find.byIcon(LucideIcons.calendarDays), findsNothing);
  });

  testWidgets('header theme toggle switches light/dark Midnight Navy theme cleanly across tabs', (tester) async {
    tester.view.physicalSize = const Size(360, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ctrl = await _makeController(seed: <Medicine>[_med('m1', 'Vitamin')]);
    await tester.pumpWidget(MedicineReminderApp(controller: ctrl));
    await tester.pumpAndSettle();

    expect(ctrl.settings.isDarkMode, isFalse);
    final lightMark = tester.widget<BrandMark>(find.byType(BrandMark));
    expect(lightMark.tabletColor, BrandColors.coral);
    expect(lightMark.capsuleColor, BrandColors.navy);

    await tester.tap(find.byIcon(LucideIcons.moon));
    await tester.pumpAndSettle();

    expect(ctrl.settings.isDarkMode, isTrue);
    expect(find.byIcon(LucideIcons.sun), findsOneWidget);
    final darkMark = tester.widget<BrandMark>(find.byType(BrandMark));
    expect(darkMark.tabletColor, BrandColors.peach);
    expect(darkMark.capsuleColor, Colors.white);
    final scaffoldTheme = Theme.of(tester.element(find.text('Medicine Reminder')));
    expect(scaffoldTheme.scaffoldBackgroundColor, const Color(0xFF091426));

    // Confirm Calendar, Medicines, and Settings render cleanly in dark mode.
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Medicines'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    final lightFinder = find.text('Light');
    await tester.scrollUntilVisible(
      lightFinder,
      250,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Dark'), findsOneWidget);
    await tester.tap(lightFinder);
    await tester.pumpAndSettle();
    expect(ctrl.settings.isDarkMode, isFalse);
  });

  testWidgets('uninitialized loading state displays BrandAppIcon cleanly', (tester) async {
    final repo = InMemoryMedicineRepository();
    final ctrl = AppController(
      repository: repo,
      clock: FakeClock(DateTime(2026, 12, 25, 8, 30)),
      nativeBridge: NoopNativeBridge(),
      notificationService: NoopNotificationService(),
      enableAutoBackup: false,
    );
    await tester.pumpWidget(MedicineReminderApp(controller: ctrl));
    await tester.pump();
    expect(find.byType(BrandAppIcon), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('TAKE TODAY -> MARK TAKEN shows Not taken (no Undo) & brief 2s toast with no Undo action', (tester) async {
    tester.view.physicalSize = const Size(360, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ctrl = await _makeController(seed: <Medicine>[_med('m1', 'Morning Vitamin')]);
    await tester.pumpWidget(MedicineReminderApp(controller: ctrl));
    await tester.pumpAndSettle();

    expect(find.text('TAKE TODAY'), findsOneWidget);
    final markBtnFinder = find.ancestor(
      of: find.text('MARK TAKEN'),
      matching: find.bySubtype<FilledButton>(),
    );
    final markSize = tester.getSize(markBtnFinder);
    await tester.tap(find.text('MARK TAKEN'));
    await tester.pumpAndSettle();

    expect(find.text('ALL DONE'), findsOneWidget);
    // Taken cards MUST show full-width "Not taken" matching MARK TAKEN size, NEVER "Undo".
    final notTakenFinder = find.ancestor(
      of: find.text('Not taken'),
      matching: find.bySubtype<OutlinedButton>(),
    );
    expect(notTakenFinder, findsOneWidget);
    final notTakenSize = tester.getSize(notTakenFinder);
    expect(notTakenSize.width, closeTo(markSize.width, 1.0));
    expect(notTakenSize.height, closeTo(markSize.height, 1.0));
    expect(find.text('Undo'), findsNothing);
    // Toast is short (auto-dismisses after 2s) and has NO Undo action.
    expect(find.text('Morning Vitamin marked Taken'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('Morning Vitamin marked Taken'), findsNothing);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Not taken'));
    await tester.pumpAndSettle();
    expect(find.text('TAKE TODAY'), findsOneWidget);
  });

  testWidgets('Hold-to-skip ignores short tap and skips only after holding 1.2s; Skipped card keeps Undo', (tester) async {
    tester.view.physicalSize = const Size(360, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ctrl = await _makeController(seed: <Medicine>[_med('m1', 'Calcium')]);
    await tester.pumpWidget(MedicineReminderApp(controller: ctrl));
    await tester.pumpAndSettle();

    final skipFinder = find.byType(HoldToSkipButton);
    expect(skipFinder, findsOneWidget);
    await tester.ensureVisible(skipFinder);
    await tester.pumpAndSettle();

    // Quick tap (200ms) MUST NOT skip.
    final g1 = await tester.startGesture(tester.getCenter(skipFinder));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await g1.up();
    await tester.pumpAndSettle();
    expect(ctrl.summaryForDate(ctrl.today).status.name, 'takeToday');
    expect(find.text('TAKE TODAY'), findsOneWidget);

    // Full 1.3s hold MUST skip, show Undo on the card, and show compact toast with NO action button!
    final g2 = await tester.startGesture(tester.getCenter(skipFinder));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1300));
    await g2.up();
    await tester.pumpAndSettle();
    expect(find.text('SKIPPED TODAY'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Undo'), findsOneWidget);
    expect(find.text('Calcium skipped'), findsOneWidget);
    expect(find.byType(SnackBarAction), findsNothing);

    // Undo restores TAKE TODAY cleanly.
    ScaffoldMessenger.of(tester.element(find.text('SKIPPED TODAY')))
        .hideCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OutlinedButton, 'Undo'));
    await tester.pumpAndSettle();
    expect(find.text('TAKE TODAY'), findsOneWidget);
  });

  testWidgets('REST DAY banner appears cleanly on skipped alternating day', (tester) async {
    final ctrl = await _makeController(
      now: DateTime(2026, 12, 26, 9, 0),
      seed: <Medicine>[_med('m1', 'Morning Vitamin')],
    );
    await tester.pumpWidget(MedicineReminderApp(controller: ctrl));
    await tester.pumpAndSettle();

    expect(find.text('REST DAY'), findsOneWidget);
    expect(find.text('MARK TAKEN'), findsNothing);
    expect(find.text('Tomorrow: TAKE 1 dose'), findsOneWidget);
  });

  testWidgets('Calendar renders distinct medicine-color dots per scheduled day and +N overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final meds = <Medicine>[
      _med('m1', 'BlueMed', colorHex: 0xFF2563EB, interval: 1),
      _med('m2', 'PinkMed', colorHex: 0xFFDB2777, interval: 1),
      _med('m3', 'AmberMed', colorHex: 0xFFD97706, interval: 1),
      _med('m4', 'VioletMed', colorHex: 0xFF7C3AED, interval: 1),
      _med('m5', 'CyanMed', colorHex: 0xFF0891B2, interval: 1),
    ];
    final ctrl = await _makeController(seed: meds);
    await tester.pumpWidget(MedicineReminderApp(controller: ctrl));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();

    expect(find.text('Sat'), findsOneWidget);
    // 5 meds on Dec 25..31 => 3 dots + "+2" indicator rendered without overflow!
    expect(find.text('+2'), findsWidgets);

    // Distinct medicine colors present inside day cells
    final hasBlue = tester.widgetList<Container>(find.byType(Container)).any(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration! as BoxDecoration).shape == BoxShape.circle &&
              (c.decoration! as BoxDecoration).color == const Color(0xFF2563EB),
        );
    final hasPink = tester.widgetList<Container>(find.byType(Container)).any(
          (c) =>
              c.decoration is BoxDecoration &&
              (c.decoration! as BoxDecoration).shape == BoxShape.circle &&
              (c.decoration! as BoxDecoration).color == const Color(0xFFDB2777),
        );
    expect(hasBlue, isTrue);
    expect(hasPink, isTrue);
  });

  testWidgets('Settings removes Home Screen Widgets doc, shows ONLY dynamic App Version footer, and switches to native Bengali', (tester) async {
    tester.view.physicalSize = const Size(360, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ctrl = await _makeController(seed: <Medicine>[_med('m1', 'Vitamin')]);
    await tester.pumpWidget(MedicineReminderApp(controller: ctrl));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Home Screen Widgets'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('App Version 1.0.0 (1)'),
      300,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();

    expect(find.text('App Version 1.0.0 (1)'), findsOneWidget);
    expect(find.text('Privacy Policy'), findsOneWidget);
    expect(find.text('Medical Disclaimer'), findsOneWidget);
    expect(find.text('Help & Support'), findsOneWidget);
    expect(find.text('support@mondallabs.com'), findsOneWidget);
    expect(find.text('Open-Source Licenses'), findsOneWidget);
    expect(find.text('Welcome & Safety Guide'), findsOneWidget);
    expect(find.textContaining('com.mondallabs'), findsNothing);

    final bridge = ctrl.nativeBridge as NoopNativeBridge;
    await tester.tap(find.text('Privacy Policy'));
    await tester.pump();
    expect(bridge.openedUrls, contains(AppL10n.privacyPolicyUrl));

    await tester.tap(find.text('Help & Support'));
    await tester.pump();
    expect(bridge.openedUrls, contains(AppL10n.supportPageUrl));

    await tester.tap(find.text('Medical Disclaimer'));
    await tester.pumpAndSettle();
    expect(find.textContaining('not a substitute for a qualified doctor'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    // Scroll back up to Language switch and toggle live to native Bangladeshi Bengali!
    await tester.scrollUntilVisible(
      find.text('বাংলা'),
      -250,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('বাংলা'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('অ্যাপ ভার্সন 1.0.0 (1)'),
      250,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('অ্যাপ ভার্সন 1.0.0 (1)'), findsOneWidget);
    expect(find.text('আজ'), findsOneWidget);
    expect(find.text('ক্যালেন্ডার'), findsOneWidget);
    expect(find.text('ওষুধ'), findsOneWidget);
    expect(find.text('সেটিংস'), findsOneWidget);

    await tester.tap(find.text('আজ'));
    await tester.pumpAndSettle();
    expect(find.byType(BrandMark), findsOneWidget);
    expect(find.text('Medicine Reminder'), findsOneWidget);
    expect(find.text('ওষুধ রিমাইন্ডার'), findsNothing);
    expect(find.text('আজ ওষুধ খেতে হবে'), findsOneWidget);
    expect(find.text('খেয়েছি'), findsOneWidget);
    expect(find.text('15 মি. পরে'), findsOneWidget);
    expect(find.text('আজকে বাদ দিন'), findsOneWidget);
    expect(find.text('কালকে কোনো ওষুধ নেই'), findsOneWidget);
  });

  testWidgets('Fresh install shows 3-step WelcomeScreen, persists completion, and adapts to landscape & tablet', (tester) async {
    tester.view.physicalSize = const Size(360, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final ctrl = await _makeController(onboardingCompleted: false);
    expect(ctrl.settings.onboardingCompleted, isFalse);

    await tester.pumpWidget(MedicineReminderApp(controller: ctrl));
    await tester.pumpAndSettle();

    expect(find.text('Simple, Calm Medicine Tracking'), findsOneWidget);
    expect(find.text('Medical Disclaimer'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    // Check landscape layout at Step 2 has zero overflow.
    tester.view.physicalSize = const Size(800, 360);
    await tester.pumpAndSettle();
    expect(find.text('Choose Language & Theme'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    // Check tablet layout at Step 3 has zero overflow.
    tester.view.physicalSize = const Size(1024, 768);
    await tester.pumpAndSettle();
    expect(find.text('Stay On Time With Reminders'), findsOneWidget);
    await tester.tap(find.text('Allow Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Notifications Allowed ✓'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    expect(ctrl.settings.onboardingCompleted, isTrue);
    expect(find.text('No medicines yet'), findsOneWidget);
  });

  testWidgets('Upgrade with existing medicines auto-skips WelcomeScreen', (tester) async {
    final ctrl = await _makeController(
      seed: <Medicine>[_med('m1', 'Existing Pill')],
      onboardingCompleted: false,
    );
    expect(ctrl.settings.onboardingCompleted, isTrue);

    await tester.pumpWidget(MedicineReminderApp(controller: ctrl));
    await tester.pumpAndSettle();
    expect(find.text('Simple, Calm Medicine Tracking'), findsNothing);
    expect(find.text('TAKE TODAY'), findsOneWidget);
  });
}
