import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../core/ids/id_generator.dart';
import '../core/result/app_result.dart';
import '../core/security/path_guard.dart';
import '../core/time/clock.dart';
import '../core/time/date_key.dart';
import '../core/time/time_of_day_key.dart';
import '../data/backup/backup_service.dart';
import '../data/media/photo_store.dart';
import '../domain/engine/action_reconciler.dart';
import '../domain/engine/adherence_engine.dart';
import '../domain/engine/report_exporter.dart';
import '../domain/engine/schedule_engine.dart';
import '../domain/models/app_settings.dart';
import '../domain/models/calendar_models.dart';
import '../domain/models/day_override.dart';
import '../domain/models/dose_log.dart';
import '../domain/models/dose_slot.dart';
import '../domain/models/medicine.dart';
import '../domain/repositories/medicine_repository.dart';
import '../l10n/app_strings.dart';
import '../platform/alarm_coordinator.dart';
import '../platform/native_bridge.dart';
import '../platform/notification_service.dart';
import '../platform/widget_sync_service.dart';

/// Central reactive coordinator between SQLite, domain engines, backups, alarms & widgets.
class AppController extends ChangeNotifier {
  AppController({
    required this.repository,
    required this.clock,
    required this.nativeBridge,
    required this.notificationService,
    this.photoStore,
    this.enableAutoBackup = true,
  })  : _alarmCoordinator = AlarmCoordinator(
          bridge: nativeBridge,
          widgetSync: WidgetSyncService(nativeBridge),
        ),
        backupService = BackupService(
          repository: repository,
          photoStore: photoStore,
        );

  final MedicineRepository repository;
  final Clock clock;
  final NativeBridge nativeBridge;
  final NotificationService notificationService;
  final PhotoStore? photoStore;
  final bool enableAutoBackup;
  final BackupService backupService;
  final AlarmCoordinator _alarmCoordinator;

  List<Medicine> _allMedicines = const <Medicine>[];
  List<DayOverride> _overrides = const <DayOverride>[];
  List<DoseLog> _logs = const <DoseLog>[];
  AppSettings _settings = const AppSettings();
  SystemHealthStatus _health = SystemHealthStatus.fallback;
  AppVersionInfo _appVersion = AppVersionInfo.fallback;
  bool _initialized = false;
  bool _busy = false;
  String? _lastError;
  int _syncRevision = 0;

  bool get initialized => _initialized;
  bool get busy => _busy;
  String? get lastError => _lastError;
  AppSettings get settings => _settings;
  AppL10n get l10n => AppL10n.ofCode(_settings.localeCode);
  SystemHealthStatus get health => _health;
  AppVersionInfo get appVersion => _appVersion;

  List<Medicine> get allMedicines => _allMedicines;
  List<Medicine> get activeMedicines =>
      _allMedicines.where((m) => !m.isDeleted).toList();
  List<Medicine> get archivedMedicines =>
      _allMedicines.where((m) => m.isDeleted).toList();
  List<DayOverride> get overrides => _overrides;
  List<DoseLog> get logs => _logs;

  DateTime get now => clock.now();
  DateKey get today => clock.today();

  Future<void> initialize() async {
    _busy = true;
    notifyListeners();
    try {
      await notificationService.init();
      await _reloadFromDb();
      await reconcileNativeActions();
      _appVersion = await nativeBridge.getAppVersion();
      await _refreshHealth();
      await _syncPlatform();
      _initialized = true;
      _lastError = null;
    } on Object catch (e) {
      _lastError = 'Failed to load data: $e';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Called on app lifecycle `resumed` to pull widget/notification taps & midnight flips.
  Future<void> onAppResumed() async {
    if (!_initialized) return;
    await reconcileNativeActions();
    await _refreshHealth();
    await _syncPlatform();
    notifyListeners();
  }

  Future<void> _reloadFromDb() async {
    _allMedicines = await repository.getMedicines(includeDeleted: true);
    _overrides = await repository.getAllOverrides();
    _logs = await repository.getAllLogs();
    _settings = await repository.getSettings();
  }

  Future<void> _refreshHealth() async {
    _health = await nativeBridge.checkSystemHealth();
  }

  /// Drains pending native Kotlin actions idempotently into SQLite.
  Future<void> reconcileNativeActions() async {
    final queued = await nativeBridge.getPendingNativeActions();
    if (queued.isEmpty) return;

    final alreadyProcessed = <String>{};
    for (final a in queued) {
      if (await repository.isNativeActionProcessed(a.actionId)) {
        alreadyProcessed.add(a.actionId);
      }
    }

    final medsById = <String, Medicine>{
      for (final m in _allMedicines) m.id: m,
    };
    final existingLogs = ScheduleEngine.indexLatestLogs(_logs);
    final result = ActionReconciler.reconcile(
      pendingActions: queued,
      alreadyProcessedIds: alreadyProcessed,
      medicinesById: medsById,
      existingLogsByInstanceKey: existingLogs,
      nowMs: clock.nowMs(),
    );

    if (result.logsToUpsert.isNotEmpty) {
      await repository.upsertLogsBatch(result.logsToUpsert);
    }
    if (result.processedActionIds.isNotEmpty) {
      await repository.markNativeActionsProcessed(
        result.processedActionIds,
        clock.nowMs(),
      );
      await nativeBridge.ackPendingNativeActions(result.processedActionIds);
    }
    await repository.pruneProcessedActionsOlderThan(
      clock.nowMs() - const Duration(days: 90).inMilliseconds,
    );
    await _reloadFromDb();
  }

  DaySummary summaryForDate(DateKey date, {String? filterMedicineId}) {
    return ScheduleEngine.resolveDay(
      date: date,
      medicines: _allMedicines,
      overrides: _overrides,
      logs: _logs,
      now: now,
      filterMedicineId: filterMedicineId,
      overdueGraceMinutes: _settings.overdueGraceMinutes,
    );
  }

  List<DaySummary> summariesForRange(
    DateKey start,
    DateKey end, {
    String? filterMedicineId,
  }) {
    return ScheduleEngine.resolveRange(
      start: start,
      end: end,
      medicines: _allMedicines,
      overrides: _overrides,
      logs: _logs,
      now: now,
      filterMedicineId: filterMedicineId,
      overdueGraceMinutes: _settings.overdueGraceMinutes,
    );
  }

  AdherenceSummary adherenceForRange(
    DateKey start,
    DateKey end, {
    String? filterMedicineId,
  }) {
    return AdherenceEngine.computeRange(
      start: start,
      end: end,
      medicines: _allMedicines,
      overrides: _overrides,
      logs: _logs,
      now: now,
      filterMedicineId: filterMedicineId,
      overdueGraceMinutes: _settings.overdueGraceMinutes,
    );
  }

  Future<void> saveMedicine(Medicine medicine) async {
    final stamped = medicine.copyWith(updatedAtMs: clock.nowMs());
    await repository.upsertMedicine(stamped);
    await _afterMutation();
  }

  Future<void> togglePauseMedicine(Medicine medicine) async {
    final nextPaused = !medicine.isPaused;
    final updated = medicine.copyWith(
      isPaused: nextPaused,
      pausedFrom: nextPaused ? today : null,
      clearPausedFrom: !nextPaused,
      updatedAtMs: clock.nowMs(),
    );
    await repository.upsertMedicine(updated);
    await _afterMutation();
  }

  Future<void> softDeleteMedicine(String medicineId) async {
    await repository.softDeleteMedicine(medicineId, clock.nowMs());
    await _afterMutation();
  }

  Future<void> restoreMedicine(String medicineId) async {
    await repository.restoreMedicine(medicineId, clock.nowMs());
    await _afterMutation();
  }

  Future<void> hardDeleteMedicine(String medicineId) async {
    await repository.hardDeleteMedicine(medicineId);
    await _afterMutation();
  }

  Future<DoseLog?> logDoseAction({
    required Medicine medicine,
    required DateKey date,
    required TimeOfDayKey time,
    required DoseLogStatus status,
    required DoseActionSource source,
    int? snoozeMinutes,
    String note = '',
  }) async {
    final prev = await repository.getLogForInstance(medicine.id, date, time.iso);
    final nowMs = clock.nowMs();
    final snoozeUntil = status == DoseLogStatus.snoozed
        ? nowMs + (snoozeMinutes ?? medicine.alertPolicy.snoozeMinutes) * 60000
        : null;

    final updated = DoseLog(
      id: prev?.id ?? IdGenerator.uuidV4(),
      medicineId: medicine.id,
      scheduledDate: date,
      scheduledTime: time,
      status: status,
      actionAtMs: nowMs,
      snoozeUntilMs: snoozeUntil,
      source: source,
      clientActionId: IdGenerator.uuidV4(),
      revision: (prev?.revision ?? 0) + 1,
      note: note,
    );

    await repository.upsertLog(updated);
    if (status == DoseLogStatus.taken || status == DoseLogStatus.skipped) {
      await _alarmCoordinator.cancelDose(
        medicineId: medicine.id,
        dateIso: date.iso,
        timeIso: time.iso,
      );
    }
    await _afterMutation();
    return prev;
  }

  Future<void> undoDose({
    required Medicine medicine,
    required DateKey date,
    required TimeOfDayKey time,
  }) async {
    await logDoseAction(
      medicine: medicine,
      date: date,
      time: time,
      status: DoseLogStatus.undone,
      source: DoseActionSource.app,
    );
  }

  /// Skips just this single date (or single slot) without touching the repeating rule.
  Future<void> addSkipDayOverride({
    required String medicineId,
    required DateKey date,
    TimeOfDayKey? time,
    String note = '',
  }) async {
    final ov = DayOverride(
      id: IdGenerator.uuidV4(),
      medicineId: medicineId,
      overrideDate: date,
      timeKey: time,
      overrideType: DayOverrideType.skipDay,
      note: note,
      createdAtMs: clock.nowMs(),
    );
    await repository.upsertOverrides(<DayOverride>[ov]);
    await _afterMutation();
  }

  /// Adds a one-off extra dose on [date] without altering the repeating rule.
  Future<void> addExtraDoseOverride({
    required String medicineId,
    required DateKey date,
    required TimeOfDayKey time,
    String note = '',
  }) async {
    final ov = DayOverride(
      id: IdGenerator.uuidV4(),
      medicineId: medicineId,
      overrideDate: date,
      timeKey: time,
      overrideType: DayOverrideType.extraDose,
      note: note,
      createdAtMs: clock.nowMs(),
    );
    await repository.upsertOverrides(<DayOverride>[ov]);
    await _afterMutation();
  }

  /// Shifts a single dose from [fromDate] to [toDate] via a linked `shiftOut`+`shiftIn` pair.
  Future<void> shiftSingleDose({
    required String medicineId,
    required DateKey fromDate,
    required TimeOfDayKey fromTime,
    required DateKey toDate,
    required TimeOfDayKey toTime,
    String note = '',
  }) async {
    final outId = IdGenerator.uuidV4();
    final inId = IdGenerator.uuidV4();
    final nowMs = clock.nowMs();
    await repository.upsertOverrides(<DayOverride>[
      DayOverride(
        id: outId,
        medicineId: medicineId,
        overrideDate: fromDate,
        timeKey: fromTime,
        overrideType: DayOverrideType.shiftOut,
        pairedOverrideId: inId,
        linkedDate: toDate,
        note: note,
        createdAtMs: nowMs,
      ),
      DayOverride(
        id: inId,
        medicineId: medicineId,
        overrideDate: toDate,
        timeKey: toTime,
        overrideType: DayOverrideType.shiftIn,
        pairedOverrideId: outId,
        linkedDate: fromDate,
        note: note,
        createdAtMs: nowMs,
      ),
    ]);
    await _alarmCoordinator.cancelDose(
      medicineId: medicineId,
      dateIso: fromDate.iso,
      timeIso: fromTime.iso,
    );
    await _afterMutation();
  }

  Future<void> removeOverride(String overrideId) async {
    await repository.deleteOverrideAndPair(overrideId);
    await _afterMutation();
  }

  Future<void> updateSettings(AppSettings next) async {
    await repository.saveSettings(next);
    _settings = next;
    notifyListeners();
    await _syncPlatformSerialized();
    await _maybeAutoBackup();
  }

  Future<void> _afterMutation() async {
    await _reloadFromDb();
    // Notify UI immediately after SQLite commit so taps feel instant (<10 ms)
    // and Calendar/Today never display stale data while disk/widget sync runs.
    notifyListeners();
    await _syncPlatformSerialized();
    await _maybeAutoBackup();
  }

  Future<void> _syncPlatformSerialized() async {
    final myRev = ++_syncRevision;
    try {
      await _syncPlatform();
    } on Object {
      // Non-fatal: DB remains canonical.
    }
    if (myRev != _syncRevision) return;
  }

  Future<void> _syncPlatform() async {
    await _alarmCoordinator.syncAll(
      medicines: _allMedicines,
      overrides: _overrides,
      logs: _logs,
      settings: _settings,
      now: now,
    );
  }

  /// Writes a rolling backup to `Documents/MedicineReminder/` after changes.
  Future<String?> exportBackupNow({bool manualTimestamp = false}) async {
    final nowMs = clock.nowMs();
    final (json, env) = await backupService.createBackupJson(exportedAtMs: nowMs);
    final filename = manualTimestamp
        ? PathGuard.safeExportFilename(
            'medicine_backup_${today.iso}_$nowMs',
            'json',
          )
        : 'backup_latest.json';
    final saved = await nativeBridge.saveDocumentFile(
      subfolder: 'MedicineReminder',
      filename: filename,
      content: json,
      mimeType: 'application/json',
    );
    if (saved != null) {
      final updated = _settings.copyWith(
        lastBackupAtMs: nowMs,
        lastBackupChecksum: env.sha256,
        lastBackupFileName: saved,
      );
      await repository.saveSettings(updated);
      _settings = updated;
    }
    return saved;
  }

  Future<void> _maybeAutoBackup() async {
    if (!enableAutoBackup) return;
    try {
      await exportBackupNow(manualTimestamp: false);
    } on Object {
      // Never block user interaction if auto-backup fails temporarily.
    }
  }

  Future<AppResult<void>> restoreFromJson(String rawJson) async {
    final parsed = backupService.parseAndVerify(rawJson);
    return parsed.when(
      err: (e) async => Err(e),
      ok: (env) async {
        File? rollbackFile;
        try {
          final appDir = await getApplicationSupportDirectory();
          rollbackFile = File('${appDir.path}/pre_restore_rollback.json');
        } on Object {
          rollbackFile = null;
        }
        final applied = await backupService.applyRestore(
          env,
          safetyRollbackFile: rollbackFile,
          nowMs: clock.nowMs(),
        );
        if (applied.isOk) {
          await _reloadFromDb();
          await _syncPlatform();
          notifyListeners();
        }
        return applied;
      },
    );
  }

  Future<({String textContent, String csvContent, String? savedTextPath, String? savedCsvPath})>
      generateDoctorReport({
    required DateKey start,
    required DateKey end,
    String? filterMedicineId,
  }) async {
    final text = ReportExporter.buildPlainText(
      start: start,
      end: end,
      medicines: _allMedicines,
      overrides: _overrides,
      logs: _logs,
      now: now,
      filterMedicineId: filterMedicineId,
    );
    final csv = ReportExporter.buildCsv(
      start: start,
      end: end,
      medicines: _allMedicines,
      overrides: _overrides,
      logs: _logs,
      now: now,
      filterMedicineId: filterMedicineId,
    );

    final stem = 'doctor_summary_${start.iso}_to_${end.iso}';
    final txtName = PathGuard.safeExportFilename(stem, 'txt');
    final csvName = PathGuard.safeExportFilename(stem, 'csv');
    final savedTxt = await nativeBridge.saveDocumentFile(
      subfolder: 'MedicineReminder/reports',
      filename: txtName,
      content: text,
      mimeType: 'text/plain',
    );
    final savedCsv = await nativeBridge.saveDocumentFile(
      subfolder: 'MedicineReminder/reports',
      filename: csvName,
      content: csv,
      mimeType: 'text/csv',
    );
    return (
      textContent: text,
      csvContent: csv,
      savedTextPath: savedTxt,
      savedCsvPath: savedCsv,
    );
  }
}
