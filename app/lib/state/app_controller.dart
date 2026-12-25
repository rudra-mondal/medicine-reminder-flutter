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
    this.autoBackupDebounce = const Duration(milliseconds: 1500),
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
  final Duration autoBackupDebounce;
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
  bool _disposed = false;
  String? _lastError;
  int _syncRevision = 0;
  Timer? _autoBackupTimer;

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

  @override
  void dispose() {
    _disposed = true;
    _autoBackupTimer?.cancel();
    _autoBackupTimer = null;
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> initialize() async {
    _busy = true;
    _safeNotify();
    try {
      await notificationService.init();
      await _reloadFromDb();
      await reconcileNativeActions();
      _appVersion = await nativeBridge.getAppVersion();
      await _refreshHealth();
      // Safely remove only orphaned thumbnails not referenced by any active or archived medicine.
      if (photoStore != null) {
        try {
          await photoStore!.pruneOrphanPhotos(
            _allMedicines.map((m) => m.photoRelPath),
          );
        } on Object {
          // Non-fatal maintenance.
        }
      }
      await _syncPlatform();
      _initialized = true;
      _lastError = null;
    } on Object catch (e) {
      _lastError = 'Failed to load data: $e';
    } finally {
      _busy = false;
      _safeNotify();
    }
  }

  /// Called on app lifecycle `resumed` to pull widget/notification taps & midnight flips.
  Future<void> onAppResumed() async {
    if (!_initialized) return;
    await reconcileNativeActions();
    await _refreshHealth();
    await _syncPlatformSerialized();
    _safeNotify();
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
      // Adjust stock counters for newly taken doses reconciled from widgets/notifications.
      for (final log in result.logsToUpsert) {
        final med = medsById[log.medicineId];
        if (med == null || med.stockOnHand == null) continue;
        final prev = existingLogs[log.instanceKey];
        final wasTaken = prev?.status == DoseLogStatus.taken;
        final isTaken = log.status == DoseLogStatus.taken;
        final units = log.unitsTaken ??
            med.effectiveSlots
                .where((s) => s.time == log.scheduledTime)
                .firstOrNull
                ?.units ??
            med.unitsPerDose;
        if (!wasTaken && isTaken) {
          final next = ((med.stockOnHand! - units) * 1000).round() / 1000.0;
          final updatedMed = med.copyWith(
            stockOnHand: next < 0 ? 0.0 : next,
            updatedAtMs: clock.nowMs(),
          );
          medsById[med.id] = updatedMed;
          await repository.upsertMedicine(updatedMed);
        } else if (wasTaken && !isTaken) {
          final next = ((med.stockOnHand! + (prev?.unitsTaken ?? units)) * 1000).round() / 1000.0;
          final updatedMed = med.copyWith(
            stockOnHand: next,
            updatedAtMs: clock.nowMs(),
          );
          medsById[med.id] = updatedMed;
          await repository.upsertMedicine(updatedMed);
        }
      }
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

  QuantityCourseProjection? projectionForMedicine(Medicine medicine) {
    if (!medicine.isQuantityCourse) return null;
    final latestLogs = ScheduleEngine.indexLatestLogs(_logs);
    return ScheduleEngine.projectQuantityCourse(
      medicine: medicine,
      overrides: _overrides,
      latestLogByKey: latestLogs,
    );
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

  /// Saves a medicine and returns `true` if today's Taken/Skipped status was migrated
  /// cleanly across a mid-day dose-time edit (preventing accidental double-dosing!).
  Future<bool> saveMedicine(Medicine medicine) async {
    final wasEmpty = activeMedicines.isEmpty;
    final prev = await repository.getMedicineById(medicine.id);
    final stamped = medicine.copyWith(updatedAtMs: clock.nowMs());
    await repository.upsertMedicine(stamped);

    var migratedTodayLog = false;
    if (prev != null) {
      migratedTodayLog = await _preserveTodayLogsOnTimeEdit(prev, stamped);
    }

    // Request notification permission cleanly on Android 13-16 when adding the first medicine.
    if (wasEmpty && !_health.notificationsEnabled) {
      unawaited(notificationService.requestPermissions());
    }

    await _afterMutation();
    return migratedTodayLog;
  }

  /// Migrates today's `taken` or `skipped` log when a user edits a dose time in place
  /// (e.g., `10:26 AM` -> `10:30 AM`), matched strictly 1-to-1 in chronological order.
  Future<bool> _preserveTodayLogsOnTimeEdit(
    Medicine prev,
    Medicine next,
  ) async {
    final oldTimes = prev.doseTimes.toSet();
    final newTimes = next.doseTimes.toSet();
    final removed = oldTimes.difference(newTimes).toList()..sort();
    final added = newTimes.difference(oldTimes).toList()..sort();
    if (removed.isEmpty || removed.length != added.length) return false;

    final toUpsert = <DoseLog>[];
    for (var i = 0; i < removed.length; i++) {
      final oldTime = removed[i];
      final newTime = added[i];
      final oldLog = await repository.getLogForInstance(prev.id, today, oldTime.iso);
      if (oldLog == null) continue;
      if (oldLog.status != DoseLogStatus.taken &&
          oldLog.status != DoseLogStatus.skipped) {
        continue;
      }
      final existingAtNew =
          await repository.getLogForInstance(next.id, today, newTime.iso);
      if (existingAtNew != null && existingAtNew.actionAtMs >= oldLog.actionAtMs) {
        continue;
      }
      toUpsert.add(
        DoseLog(
          id: existingAtNew?.id ?? IdGenerator.uuidV4(),
          medicineId: next.id,
          scheduledDate: today,
          scheduledTime: newTime,
          status: oldLog.status,
          actionAtMs: oldLog.actionAtMs,
          source: oldLog.source,
          clientActionId: IdGenerator.uuidV4(),
          revision: (existingAtNew?.revision ?? 0) + 1,
          note: oldLog.note,
        ),
      );
      unawaited(
        _alarmCoordinator.cancelDose(
          medicineId: next.id,
          dateIso: today.iso,
          timeIso: oldTime.iso,
        ),
      );
      unawaited(
        _alarmCoordinator.cancelDose(
          medicineId: next.id,
          dateIso: today.iso,
          timeIso: newTime.iso,
        ),
      );
    }

    if (toUpsert.isNotEmpty) {
      await repository.upsertLogsBatch(toUpsert);
      return true;
    }
    return false;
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
    if (photoStore != null) {
      try {
        await photoStore!.pruneOrphanPhotos(
          _allMedicines.map((m) => m.photoRelPath),
        );
      } on Object {
        // Non-fatal.
      }
    }
  }

  Future<DoseLog?> logDoseAction({
    required Medicine medicine,
    required DateKey date,
    required TimeOfDayKey time,
    required DoseLogStatus status,
    required DoseActionSource source,
    int? snoozeMinutes,
    double? unitsTaken,
    String note = '',
  }) async {
    final prev = await repository.getLogForInstance(medicine.id, date, time.iso);
    final nowMs = clock.nowMs();
    final snoozeUntil = status == DoseLogStatus.snoozed
        ? nowMs + (snoozeMinutes ?? medicine.alertPolicy.snoozeMinutes) * 60000
        : null;
    final resolvedUnits = unitsTaken ??
        medicine.effectiveSlots
            .where((s) => s.time == time)
            .firstOrNull
            ?.units ??
        medicine.unitsPerDose;

    final updated = DoseLog(
      id: prev?.id ?? IdGenerator.uuidV4(),
      medicineId: medicine.id,
      scheduledDate: date,
      scheduledTime: time,
      status: status,
      actionAtMs: nowMs,
      snoozeUntilMs: snoozeUntil,
      unitsTaken: status == DoseLogStatus.taken ? resolvedUnits : null,
      source: source,
      clientActionId: IdGenerator.uuidV4(),
      revision: (prev?.revision ?? 0) + 1,
      note: note,
    );

    await repository.upsertLog(updated);

    // Keep orthogonal pharmacy stock counter synced atomically when enabled.
    final freshMed = await repository.getMedicineById(medicine.id) ?? medicine;
    if (freshMed.stockOnHand != null) {
      final wasTaken = prev?.status == DoseLogStatus.taken;
      final isTaken = status == DoseLogStatus.taken;
      var delta = 0.0;
      if (!wasTaken && isTaken) {
        delta = -resolvedUnits;
      } else if (wasTaken && !isTaken) {
        delta = prev?.unitsTaken ?? resolvedUnits;
      }
      if (delta != 0.0) {
        final nextStock = ((freshMed.stockOnHand! + delta) * 1000).round() / 1000.0;
        await repository.upsertMedicine(
          freshMed.copyWith(
            stockOnHand: nextStock < 0 ? 0.0 : nextStock,
            updatedAtMs: nowMs,
          ),
        );
      }
    }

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

  Future<void> restockMedicine(Medicine medicine, double addUnits) async {
    if (addUnits <= 0) return;
    final current = medicine.stockOnHand ?? 0.0;
    final nextStock = ((current + addUnits) * 1000).round() / 1000.0;
    await repository.upsertMedicine(
      medicine.copyWith(stockOnHand: nextStock, updatedAtMs: clock.nowMs()),
    );
    await _afterMutation();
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

  Future<void> addExtraDoseOverride({
    required String medicineId,
    required DateKey date,
    required TimeOfDayKey time,
    double? unitsAmount,
    String note = '',
  }) async {
    final ov = DayOverride(
      id: IdGenerator.uuidV4(),
      medicineId: medicineId,
      overrideDate: date,
      timeKey: time,
      overrideType: DayOverrideType.extraDose,
      unitsAmount: (unitsAmount != null && unitsAmount > 0) ? unitsAmount : null,
      note: note,
      createdAtMs: clock.nowMs(),
    );
    await repository.upsertOverrides(<DayOverride>[ov]);
    await _afterMutation();
  }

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
    _safeNotify();
    await _syncPlatformSerialized();
    _scheduleDebouncedAutoBackup();
  }

  Future<void> _afterMutation() async {
    await _reloadFromDb();
    _safeNotify();
    await _syncPlatformSerialized();
    _scheduleDebouncedAutoBackup();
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

  void _scheduleDebouncedAutoBackup() {
    if (!enableAutoBackup || _disposed) return;
    _autoBackupTimer?.cancel();
    _autoBackupTimer = Timer(autoBackupDebounce, () {
      if (_disposed) return;
      unawaited(
        exportBackupNow(manualTimestamp: false).catchError((_) => null),
      );
    });
  }

  /// Writes a compressed `.medr` archive to `Documents/MedicineReminder/backups/`.
  Future<String?> exportBackupNow({bool manualTimestamp = false}) async {
    _autoBackupTimer?.cancel();
    _autoBackupTimer = null;
    final nowMs = clock.nowMs();
    final (archiveBytes, env) = await backupService.createMedrArchive(
      exportedAtMs: nowMs,
      appVersion: _appVersion.versionName,
    );
    final filename = manualTimestamp
        ? PathGuard.safeExportFilename(
            'medicine_backup_${today.iso}_$nowMs',
            'medr',
          )
        : 'backup_latest.medr';
    final saved = await nativeBridge.saveDocumentBytes(
      subfolder: 'MedicineReminder/backups',
      filename: filename,
      bytes: archiveBytes,
      mimeType: 'application/octet-stream',
    );
    if (saved != null) {
      final updated = _settings.copyWith(
        lastBackupAtMs: nowMs,
        lastBackupChecksum: env.dataSha256,
        lastBackupFileName: saved,
      );
      await repository.saveSettings(updated);
      _settings = updated;
      _safeNotify();
    }
    return saved;
  }

  Future<AppResult<void>> restoreFromMedr({
    required String filename,
    required Uint8List archiveBytes,
  }) async {
    final parsed = backupService.parseAndVerifyMedr(
      filename: filename,
      archiveBytes: archiveBytes,
      isBangla: l10n.isBangla,
    );
    return parsed.when(
      err: (e) async => Err(e),
      ok: (env) async {
        File? rollbackFile;
        try {
          final appDir = await getApplicationSupportDirectory();
          rollbackFile = File('${appDir.path}/pre_restore_rollback.medr');
        } on Object {
          rollbackFile = null;
        }
        final applied = await backupService.applyRestore(
          env,
          safetyRollbackFile: rollbackFile,
          nowMs: clock.nowMs(),
          appVersion: _appVersion.versionName,
        );
        if (applied.isOk) {
          await _reloadFromDb();
          _safeNotify();
          await _syncPlatformSerialized();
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
      localeCode: _settings.localeCode,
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
