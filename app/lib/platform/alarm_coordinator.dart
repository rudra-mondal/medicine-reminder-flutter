import 'dart:convert';
import '../domain/engine/notification_planner.dart';
import '../domain/engine/widget_snapshot_builder.dart';
import '../domain/models/app_settings.dart';
import '../domain/models/day_override.dart';
import '../domain/models/dose_log.dart';
import '../domain/models/medicine.dart';
import 'native_bridge.dart';
import 'widget_sync_service.dart';

/// Single orchestration entry point keeping alarms, notifications & all 4 widgets in sync.
class AlarmCoordinator {
  const AlarmCoordinator({
    required NativeBridge bridge,
    required WidgetSyncService widgetSync,
  })  : _bridge = bridge,
        _widgetSync = widgetSync;

  final NativeBridge _bridge;
  final WidgetSyncService _widgetSync;

  Future<void> syncAll({
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required AppSettings settings,
    required DateTime now,
  }) async {
    // 1. Rebuild & push widget snapshot first (instant home screen reflection).
    final snapshotJson = WidgetSnapshotBuilder.buildJson(
      medicines: medicines,
      overrides: overrides,
      logs: logs,
      settings: settings,
      now: now,
    );
    await _widgetSync.syncSnapshot(snapshotJson);

    // 2. Rebuild & sync rolling 30-day alarm horizon (capped <=450 total triggers).
    final plan = NotificationPlanner.buildPlan(
      medicines: medicines,
      overrides: overrides,
      logs: logs,
      now: now,
      overdueGraceMinutes: settings.overdueGraceMinutes,
      localeCode: settings.localeCode,
    );

    final serializedAlarms = plan.triggers
        .map((t) => <String, Object?>{
              'id': t.id,
              'role': t.role.name,
              'medicineId': t.medicineId,
              'medicineName': t.medicineName,
              'dosageLabel': t.dosageLabel,
              'mealLabel': t.mealLabel,
              'dateIso': t.dateIso,
              'timeIso': t.timeIso,
              'triggerAtMs': t.triggerAt.millisecondsSinceEpoch,
              'title': t.title,
              'body': t.body,
              'useFullScreenAlarm': t.useFullScreenAlarm,
              'isPersistentSticky': t.isPersistentSticky,
              'snoozeMinutes': t.snoozeMinutes,
              'nagIndex': t.nagIndex,
              'photoRelPath': t.photoRelPath ?? '',
              'colorHex': t.colorHex,
            })
        .toList();

    await _bridge.syncAlarms(
      alarmsJson: jsonEncode(serializedAlarms),
      midnightAtMs: plan.midnightRolloverAt.millisecondsSinceEpoch,
    );
  }

  Future<void> cancelDose({
    required String medicineId,
    required String dateIso,
    required String timeIso,
  }) async {
    final ids = NotificationPlanner.allIdsForDose(
      medicineId: medicineId,
      dateIso: dateIso,
      timeIso: timeIso,
    );
    await _bridge.cancelDoseAlarms(
      medicineId: medicineId,
      dateIso: dateIso,
      timeIso: timeIso,
      ids: ids,
    );
  }

  Future<void> cancelMedicine(String medicineId) async {
    await _bridge.cancelMedicineAlarms(medicineId);
  }
}
