import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:medicine_reminder/app.dart';
import 'package:medicine_reminder/core/time/clock.dart';
import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';
import 'package:medicine_reminder/platform/native_bridge.dart';
import 'package:medicine_reminder/platform/notification_service.dart';
import 'package:medicine_reminder/state/app_controller.dart';
import '../helpers/in_memory_repository.dart';

Future<AppController> _makeController({
  DateTime? now,
  List<Medicine> seed = const <Medicine>[],
}) async {
  final repo = InMemoryMedicineRepository();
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
  });

  testWidgets('TAKE TODAY -> MARK TAKEN -> ALL DONE -> Undo round-trip', (tester) async {
    tester.view.physicalSize = const Size(360, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final med = Medicine(
      id: 'm1',
      name: 'Morning Vitamin',
      dosageLabel: '1 tablet',
      recurrenceType: RecurrenceType.everyNDays,
      intervalDays: 2,
      anchorDate: DateKey(2026, 12, 25),
      startDate: DateKey(2026, 12, 25),
      doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
      createdAtMs: 1000,
      updatedAtMs: 1000,
    );
    final ctrl = await _makeController(seed: <Medicine>[med]);
    await tester.pumpWidget(MedicineReminderApp(controller: ctrl));
    await tester.pumpAndSettle();

    expect(find.text('TAKE TODAY'), findsOneWidget);
    expect(find.text('Tomorrow: REST DAY (no medicine)'), findsOneWidget);

    await tester.tap(find.text('MARK TAKEN'));
    await tester.pumpAndSettle();

    expect(find.text('ALL DONE'), findsOneWidget);
    expect(find.text('Undo'), findsWidgets);

    ScaffoldMessenger.of(tester.element(find.text('ALL DONE')))
        .hideCurrentSnackBar();
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(OutlinedButton, 'Undo'));
    await tester.pumpAndSettle();
    expect(find.text('TAKE TODAY'), findsOneWidget);
  });

  testWidgets('REST DAY banner appears cleanly on skipped alternating day', (tester) async {
    final med = Medicine(
      id: 'm1',
      name: 'Morning Vitamin',
      recurrenceType: RecurrenceType.everyNDays,
      intervalDays: 2,
      anchorDate: DateKey(2026, 12, 25),
      startDate: DateKey(2026, 12, 25),
      doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
      createdAtMs: 1000,
      updatedAtMs: 1000,
    );
    final ctrl = await _makeController(
      now: DateTime(2026, 12, 26, 9, 0), // REST day!
      seed: <Medicine>[med],
    );
    await tester.pumpWidget(MedicineReminderApp(controller: ctrl));
    await tester.pumpAndSettle();

    expect(find.text('REST DAY'), findsOneWidget);
    expect(find.text('MARK TAKEN'), findsNothing);
    expect(find.text('Tomorrow: TAKE 1 dose'), findsOneWidget);
  });

  testWidgets('Calendar defaults to Saturday week start, switches Week/Month, and renders large text safely', (tester) async {
    tester.view.physicalSize = const Size(360, 806);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final med = Medicine(
      id: 'm1',
      name: 'Thyroid Pill',
      recurrenceType: RecurrenceType.everyNDays,
      intervalDays: 2,
      anchorDate: DateKey(2026, 12, 1),
      startDate: DateKey(2026, 12, 1),
      doseTimes: <TimeOfDayKey>[TimeOfDayKey(9, 0)],
      createdAtMs: 1000,
      updatedAtMs: 1000,
    );
    final ctrl = await _makeController(seed: <Medicine>[med]);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.25)),
        child: MedicineReminderApp(controller: ctrl),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();

    expect(find.text('Sat'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(find.text('Monthly Adherence'), findsOneWidget);

    await tester.drag(find.byType(ListView).last, const Offset(0, 350));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();
    expect(find.textContaining('REST DAY'), findsWidgets);
  });
}
