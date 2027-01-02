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
import '../domain/models/backup_envelope.dart';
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
    this.rollbackFileOverride,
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
  final File? rollbackFileOverride;
  final BackupService backupService;
  final AlarmCoordinator _alarmCoordinator;

  List<Medicine> _allMedicines = const <Medicine>[];
  List<DayOverride> _overrides = const <DayOverride>[];
  List<DoseLog> _logs = const <DoseLog>[];
  Map<String, DoseLog> _latestLogsByKey = const <String, DoseLog>{};
  Map<String, QuantityCourseProjection> _quantityProjectionsById =
      const <String, QuantityCourseProjection>{};
  AppSettings _settings = const AppSettings();
  SystemHealthStatus _health = SystemHealthStatus.fallback;
  AppVersionInfo _appVersion = AppVersionInfo.fallback;
  bool _initialized = false;
  bool _initFailed = false;
  bool _busy = false;
  bool _disposed = false;
  String? _lastError;
  Timer? _autoBackupTimer;

  // Single-flight async queue + true serialized platform sync.
  Future<void> _opTail = Future<void>.value();
  bool _syncRunning = false;
  bool _syncDirty = false;
  bool _hasRollbackFile = false;

  bool get initialized => _initialized;
  bool get initFailed => _initFailed;
  bool get busy => _busy;
  String? get lastError => _lastError;
  AppSettings get settings => _settings;
  AppL10n get l10n => AppL10n.ofCode(_settings.localeCode);
  SystemHealthStatus get health => _health;
  AppVersionInfo get appVersion => _appVersion;
  bool get hasRollbackFile => _hasRollbackFile;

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

  /// Serializes mutations so rapid taps or resume reconciliation never race on DB or stock.
  Future<T> _enqueue<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _opTail = _opTail.then((_) async {
      try {
        completer.complete(await action());
      } on Object catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<File?> _resolveRollbackFile() async {
    if (rollbackFileOverride != null) return rollbackFileOverride;
    // Unit/widget tests set enableAutoBackup: false and must not hit host path_provider inside FakeAsync.
    if (!enableAutoBackup) return null;
    try {
      final appDir = await getApplicationSupportDirectory()
          .timeout(const Duration(seconds: 2));
      return File('${appDir.path}/pre_restore_rollback.medr');
    } on Object {
      return null;
    }
  }

  Future<void> _refreshRollbackFlag() async {
    final file = await _resolveRollbackFile();
    if (file == null) {
      _hasRollbackFile = false;
      return;
    }
    try {
      _hasRollbackFile = await file.exists() && await file.length() > 0;
    } on Object {
      _hasRollbackFile = false;
    }
  }

  Future<void> initialize() => _enqueue(() async {
        _busy = true;
        _initFailed = false;
        _lastError = null;
        _safeNotify();
        try {
          await notificationService.init();
          await _reloadFromDb();
          await _reconcileNativeActionsInner();
          // Upgrades from pre-onboarding versions already have medicines — skip welcome automatically.
          if (!_settings.onboardingCompleted && _allMedicines.isNotEmpty) {
            final updated = _settings.copyWith(onboardingCompleted: true);
            await repository.saveSettings(updated);
            _settings = updated;
          }
          _appVersion = await nativeBridge.getAppVersion();
          await _refreshHealth();
          await _refreshRollbackFlag();
          if (photoStore != null) {
            try {
              await photoStore!.pruneOrphanPhotos(
                _allMedicines.map((m) => m.photoRelPath),
              );
            } on Object {
              // Non-fatal maintenance.
            }
          }
          await _syncPlatformSerialized();
          _initialized = true;
          _initFailed = false;
          _lastError = null;
        } on Object catch (e) {
          _initFailed = true;
          _lastError = e.toString();
        } finally {
          _busy = false;
          _safeNotify();
        }
      });

  Future<void> retryInitialize() => initialize();

  /// Called on app lifecycle `resumed` to pull widget/notification taps & midnight flips.
  Future<void> onAppResumed() => _enqueue(() async {
        if (!_initialized) return;
        await _reconcileNativeActionsInner();
        await _refreshHealth();
        await _refreshRollbackFlag();
        await _syncPlatformSerialized();
        _safeNotify();
      });

  /// Flushes any pending debounced auto-backup when the app goes to background.
  Future<void> onAppPaused() async {
    if (!_initialized || !enableAutoBackup) return;
    if (_autoBackupTimer == null || !_autoBackupTimer!.isActive) return;
    _autoBackupTimer?.cancel();
    _autoBackupTimer = null;
    try {
      await _enqueue(() => _exportBackupNowInner(manualTimestamp: false));
    } on Object {
      // Non-fatal background flush.
    }
  }

  Future<void> _reloadFromDb() async {
    _allMedicines = await repository.getMedicines(includeDeleted: true);
    _overrides = await repository.getAllOverrides();
    _logs = await repository.getAllLogs();
    _settings = await repository.getSettings();
    _rebuildCaches();
  }

  void _rebuildCaches() {
    _latestLogsByKey = ScheduleEngine.indexLatestLogs(_logs);
    final projections = <String, QuantityCourseProjection>{};
    for (final m in _allMedicines) {
      if (m.isQuantityCourse) {
        projections[m.id] = ScheduleEngine.projectQuantityCourse(
          medicine: m,
          overrides: _overrides,
          latestLogByKey: _latestLogsByKey,
        );
      }
    }
    _quantityProjectionsById = projections;
  }

  Future<void> _refreshHealth() async {
    _health = await nativeBridge.checkSystemHealth();
  }

  /// Public wrapper draining pending native Kotlin actions idempotently into SQLite.
  Future<void> reconcileNativeActions() => _enqueue(_reconcileNativeActionsInner);

  Future<void> _reconcileNativeActionsInner() async {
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
    final result = ActionReconciler.reconcile(
      pendingActions: queued,
      alreadyProcessedIds: alreadyProcessed,
      medicinesById: medsById,
      existingLogsByInstanceKey: _latestLogsByKey,
      nowMs: clock.nowMs(),
    );

    if (result.logsToUpsert.isNotEmpty) {
      final nowMs = clock.nowMs();
      for (final log in result.logsToUpsert) {
        final med = medsById[log.medicineId];
        final adjustStock =
            med != null && !med.isDeleted && med.stockOnHand != null;
        final slotUnits = med == null
            ? 1.0
            : (ScheduleEngine.slotsForDate(med, log.scheduledDate)
                    .where((s) => s.time == log.scheduledTime)
                    .firstOrNull
                    ?.units ??
                med.unitsPerDose);
        final resolvedUnits = log.unitsTaken ?? slotUnits;
        await repository.recordDoseWithStock(
          log: log,
          resolvedUnits: resolvedUnits,
          adjustStock: adjustStock,
          nowMs: nowMs,
        );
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
    return _quantityProjectionsById[medicine.id] ??
        ScheduleEngine.projectQuantityCourse(
          medicine: medicine,
          overrides: _overrides,
          latestLogByKey: _latestLogsByKey,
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
      precomputedProjections: _quantityProjectionsById,
      precomputedLogs: _latestLogsByKey,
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
      precomputedProjections: _quantityProjectionsById,
      precomputedLogs: _latestLogsByKey,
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
      precomputedProjections: _quantityProjectionsById,
      precomputedLogs: _latestLogsByKey,
    );
  }

  /// Saves a medicine without wiping history (`C0`) and migrates historical `dose_logs`
  /// and `day_overrides` across in-place slot time edits.
  /// Returns `true` if today's Taken/Skipped status was migrated.
  Future<bool> saveMedicine(Medicine medicine) => _enqueue(() async {
        final wasEmpty = activeMedicines.isEmpty;
        final prev = await repository.getMedicineById(medicine.id);
        final stamped = medicine.copyWith(updatedAtMs: clock.nowMs());
        await repository.upsertMedicine(stamped);

        var migratedTodayLog = false;
        if (prev != null) {
          migratedTodayLog = await _preserveLogsOnTimeEdit(prev, stamped);
        }

        // Immediately clean replaced photo if orphaned (zero grace only on explicit replacement).
        if (prev != null &&
            prev.photoRelPath != null &&
            prev.photoRelPath != stamped.photoRelPath &&
            photoStore != null) {
          try {
            final allRefs = <String?>[
              ..._allMedicines
                  .where((m) => m.id != stamped.id)
                  .map((m) => m.photoRelPath),
              stamped.photoRelPath,
            ];
            await photoStore!.pruneOrphanPhotos(allRefs, graceWindow: Duration.zero);
          } on Object {
            // Non-fatal cleanup.
          }
        }

        if (wasEmpty && !_health.notificationsEnabled) {
          unawaited(notificationService.requestPermissions());
        }

        await _afterMutation();
        return migratedTodayLog;
      });

  Map<String, String> _mapChangedSlotTimes(
    List<DoseSlotConfig> prevSlots,
    List<DoseSlotConfig> nextSlots,
  ) {
    final oldTimes = prevSlots.map((s) => s.time).toSet();
    final newTimes = nextSlots.map((s) => s.time).toSet();
    final removed = oldTimes.difference(newTimes).toList()..sort();
    final added = newTimes.difference(oldTimes).toList()..sort();
    if (removed.isEmpty || added.isEmpty) return const <String, String>{};

    final mapping = <String, String>{};
    final unusedAdded = List<TimeOfDayKey>.of(added);

    // Pass 1: Match by semantic Bela (handles edit-time + add-new-bela cleanly).
    final unmatchedRemoved = <TimeOfDayKey>[];
    for (final oldTime in removed) {
      final oldSlot = prevSlots.firstWhere((s) => s.time == oldTime);
      final sameBelaIdx = unusedAdded.indexWhere((candTime) {
        final newSlot = nextSlots.firstWhere((s) => s.time == candTime);
        return newSlot.bela == oldSlot.bela;
      });
      if (sameBelaIdx >= 0) {
        final newTime = unusedAdded.removeAt(sameBelaIdx);
        mapping[oldTime.iso] = newTime.iso;
      } else {
        unmatchedRemoved.add(oldTime);
      }
    }

    // Pass 2: Chronological fallback only if counts match exactly.
    if (unmatchedRemoved.isNotEmpty &&
        unmatchedRemoved.length == unusedAdded.length) {
      for (var i = 0; i < unmatchedRemoved.length; i++) {
        mapping[unmatchedRemoved[i].iso] = unusedAdded[i].iso;
      }
    }
    return mapping;
  }

  /// Matches removed/added slot times by `Bela` first (falling back to chronological 1-to-1)
  /// so editing a dose time (even in Phase 2+ of a multi-step taper or alongside adding another bela)
  /// preserves ALL past `dose_logs` (including `unitsTaken`) and `day_overrides`.
  Future<bool> _preserveLogsOnTimeEdit(
    Medicine prev,
    Medicine next,
  ) async {
    var todayHadLog = false;
    final cancelTimeIsos = <String>{};

    if (prev.hasPhases || next.hasPhases) {
      if (!prev.hasPhases || !next.hasPhases) return false;
      final sharedCount = prev.phases!.length < next.phases!.length
          ? prev.phases!.length
          : next.phases!.length;
      var cursor = prev.startDate;
      for (var i = 0; i < sharedCount; i++) {
        final prevPhase = prev.phases![i];
        final nextPhase = next.phases![i];
        final duration = prevPhase.durationDays.clamp(1, 365);
        final phaseStart = cursor;
        final phaseEnd = cursor.addDays(duration - 1);
        cursor = cursor.addDays(duration);

        final mapping = _mapChangedSlotTimes(prevPhase.slots, nextPhase.slots);
        if (mapping.isEmpty) continue;

        final todayInPhase =
            today.isOnOrAfter(phaseStart) && today.isOnOrBefore(phaseEnd);
        if (todayInPhase) {
          for (final entry in mapping.entries) {
            final existing =
                _latestLogsByKey['${prev.id}|${today.iso}|${entry.key}'];
            if (existing != null &&
                (existing.status == DoseLogStatus.taken ||
                    existing.status == DoseLogStatus.skipped)) {
              todayHadLog = true;
            }
            cancelTimeIsos.add(entry.key);
            cancelTimeIsos.add(entry.value);
          }
        }

        await repository.migrateSlotTimeHistory(
          medicineId: next.id,
          oldToNewTimeIso: mapping,
          startDate: phaseStart,
          endDate: phaseEnd,
        );
      }
    } else {
      final mapping =
          _mapChangedSlotTimes(prev.effectiveSlots, next.effectiveSlots);
      if (mapping.isEmpty) return false;

      todayHadLog = mapping.keys.any((oldIso) {
        final existing = _latestLogsByKey['${prev.id}|${today.iso}|$oldIso'];
        return existing != null &&
            (existing.status == DoseLogStatus.taken ||
                existing.status == DoseLogStatus.skipped);
      });

      await repository.migrateSlotTimeHistory(
        medicineId: next.id,
        oldToNewTimeIso: mapping,
      );

      for (final entry in mapping.entries) {
        cancelTimeIsos.add(entry.key);
        cancelTimeIsos.add(entry.value);
      }
    }

    for (final timeIso in cancelTimeIsos) {
      unawaited(
        _alarmCoordinator.cancelDose(
          medicineId: next.id,
          dateIso: today.iso,
          timeIso: timeIso,
        ),
      );
    }
    return todayHadLog;
  }

  Future<void> togglePauseMedicine(Medicine medicine) => _enqueue(() async {
        final fresh = await repository.getMedicineById(medicine.id) ?? medicine;
        final nextPaused = !fresh.isPaused;
        final updated = fresh.copyWith(
          isPaused: nextPaused,
          pausedFrom: nextPaused ? today : null,
          clearPausedFrom: !nextPaused,
          updatedAtMs: clock.nowMs(),
        );
        await repository.upsertMedicine(updated);
        if (nextPaused) {
          await _alarmCoordinator.cancelMedicine(fresh.id);
        }
        await _afterMutation();
      });

  Future<void> softDeleteMedicine(String medicineId) => _enqueue(() async {
        await repository.softDeleteMedicine(medicineId, clock.nowMs());
        await _alarmCoordinator.cancelMedicine(medicineId);
        await _afterMutation();
      });

  Future<void> restoreMedicine(String medicineId) => _enqueue(() async {
        await repository.restoreMedicine(medicineId, clock.nowMs());
        await _afterMutation();
      });

  Future<void> hardDeleteMedicine(String medicineId) => _enqueue(() async {
        await _alarmCoordinator.cancelMedicine(medicineId);
        await repository.hardDeleteMedicine(medicineId);
        await _afterMutation();
        if (photoStore != null) {
          try {
            await photoStore!.pruneOrphanPhotos(
              _allMedicines.map((m) => m.photoRelPath),
              graceWindow: Duration.zero,
            );
          } on Object {
            // Non-fatal.
          }
        }
      });

  Future<DoseLog?> logDoseAction({
    required Medicine medicine,
    required DateKey date,
    required TimeOfDayKey time,
    required DoseLogStatus status,
    required DoseActionSource source,
    int? snoozeMinutes,
    double? unitsTaken,
    String note = '',
  }) =>
      _enqueue(() async {
        final freshMed = await repository.getMedicineById(medicine.id) ?? medicine;
        final prev =
            await repository.getLogForInstance(freshMed.id, date, time.iso);
        final nowMs = clock.nowMs();
        final snoozeUntil = status == DoseLogStatus.snoozed
            ? nowMs +
                (snoozeMinutes ?? freshMed.alertPolicy.snoozeMinutes) * 60000
            : null;
        final resolvedUnits = unitsTaken ??
            ScheduleEngine.slotsForDate(freshMed, date)
                .where((s) => s.time == time)
                .firstOrNull
                ?.units ??
            freshMed.unitsPerDose;

        final updated = DoseLog(
          id: prev?.id ?? IdGenerator.uuidV4(),
          medicineId: freshMed.id,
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

        final returnedPrev = await repository.recordDoseWithStock(
          log: updated,
          resolvedUnits: resolvedUnits,
          adjustStock: !freshMed.isDeleted && freshMed.stockOnHand != null,
          nowMs: nowMs,
        );

        if (status == DoseLogStatus.taken || status == DoseLogStatus.skipped) {
          await _alarmCoordinator.cancelDose(
            medicineId: freshMed.id,
            dateIso: date.iso,
            timeIso: time.iso,
          );
        }
        await _afterMutation();
        return returnedPrev;
      });

  Future<void> restockMedicine(Medicine medicine, double addUnits) =>
      _enqueue(() async {
        if (addUnits <= 0 || !addUnits.isFinite) return;
        final fresh = await repository.getMedicineById(medicine.id) ?? medicine;
        final current = fresh.stockOnHand ?? 0.0;
        final nextStock = ((current + addUnits) * 1000).round() / 1000.0;
        await repository.upsertMedicine(
          fresh.copyWith(stockOnHand: nextStock, updatedAtMs: clock.nowMs()),
        );
        await _afterMutation();
      });

  Future<void> undoDose({
    required Medicine medicine,
    required DateKey date,
    required TimeOfDayKey time,
  }) =>
      logDoseAction(
        medicine: medicine,
        date: date,
        time: time,
        status: DoseLogStatus.undone,
        source: DoseActionSource.app,
      );

  Future<void> addSkipDayOverride({
    required String medicineId,
    required DateKey date,
    TimeOfDayKey? time,
    String note = '',
  }) =>
      _enqueue(() async {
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
      });

  Future<void> addExtraDoseOverride({
    required String medicineId,
    required DateKey date,
    required TimeOfDayKey time,
    double? unitsAmount,
    String note = '',
  }) =>
      _enqueue(() async {
        final ov = DayOverride(
          id: IdGenerator.uuidV4(),
          medicineId: medicineId,
          overrideDate: date,
          timeKey: time,
          overrideType: DayOverrideType.extraDose,
          unitsAmount:
              (unitsAmount != null && unitsAmount > 0) ? unitsAmount : null,
          note: note,
          createdAtMs: clock.nowMs(),
        );
        await repository.upsertOverrides(<DayOverride>[ov]);
        await _afterMutation();
      });

  Future<void> shiftSingleDose({
    required String medicineId,
    required DateKey fromDate,
    required TimeOfDayKey fromTime,
    required DateKey toDate,
    required TimeOfDayKey toTime,
    double? unitsAmount,
    String note = '',
  }) =>
      _enqueue(() async {
        final med = await repository.getMedicineById(medicineId);
        final resolvedUnits = unitsAmount ??
            (med == null
                ? null
                : (ScheduleEngine.slotsForDate(med, fromDate)
                        .where((s) => s.time == fromTime)
                        .firstOrNull
                        ?.units ??
                    med.unitsPerDose));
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
            unitsAmount: resolvedUnits,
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
            unitsAmount: resolvedUnits,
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
      });

  Future<void> removeOverride(String overrideId) => _enqueue(() async {
        await repository.deleteOverrideAndPair(overrideId);
        await _afterMutation();
      });

  Future<void> completeOnboarding() => _enqueue(() async {
        if (_settings.onboardingCompleted) return;
        final next = _settings.copyWith(onboardingCompleted: true);
        await repository.saveSettings(next);
        _settings = next;
        _safeNotify();
      });

  Future<void> updateSettings(AppSettings next) => _enqueue(() async {
        await repository.saveSettings(next);
        _settings = next;
        _safeNotify();
        await _syncPlatformSerialized();
        _scheduleDebouncedAutoBackup();
      });

  Future<void> _afterMutation() async {
    await _reloadFromDb();
    _safeNotify();
    await _syncPlatformSerialized();
    _scheduleDebouncedAutoBackup();
  }

  /// True single-flight serialized sync loop: concurrent calls mark `_syncDirty`
  /// so the latest DB snapshot ALWAYS wins and stale alarm plans never overwrite new ones.
  Future<void> _syncPlatformSerialized() async {
    _syncDirty = true;
    if (_syncRunning) return;
    _syncRunning = true;
    try {
      while (_syncDirty && !_disposed) {
        _syncDirty = false;
        try {
          await _syncPlatform();
        } on Object {
          // Non-fatal: DB remains canonical.
        }
      }
    } finally {
      _syncRunning = false;
    }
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
  Future<String?> exportBackupNow({bool manualTimestamp = false}) =>
      _enqueue(() => _exportBackupNowInner(manualTimestamp: manualTimestamp));

  Future<String?> _exportBackupNowInner({bool manualTimestamp = false}) async {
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

  /// Builds fresh `.medr` bytes for immediate sharing without modifying saved settings.
  Future<(String filename, Uint8List bytes)> buildBackupBytesForShare() async {
    final nowMs = clock.nowMs();
    final (bytes, _) = await backupService.createMedrArchive(
      exportedAtMs: nowMs,
      appVersion: _appVersion.versionName,
    );
    final filename = PathGuard.safeExportFilename(
      'medicine_backup_${today.iso}',
      'medr',
    );
    return (filename, bytes);
  }

  Future<AppResult<void>> restoreFromMedr({
    required String filename,
    required Uint8List archiveBytes,
  }) =>
      _enqueue(() async {
        final parsed = backupService.parseAndVerifyMedr(
          filename: filename,
          archiveBytes: archiveBytes,
          isBangla: l10n.isBangla,
        );
        return parsed.when(
          err: (e) async => Err(e),
          ok: (env) => _restoreFromEnvelopeInner(env),
        );
      });

  /// Single-pass restore accepting an already-verified [BackupEnvelope].
  Future<AppResult<void>> restoreFromEnvelope(BackupEnvelope envelope) =>
      _enqueue(() => _restoreFromEnvelopeInner(envelope));

  Future<AppResult<void>> _restoreFromEnvelopeInner(
    BackupEnvelope envelope,
  ) async {
    // Cancel pending debounced auto-backup so pre-restore state never races post-restore state.
    _autoBackupTimer?.cancel();
    _autoBackupTimer = null;

    final rollbackFile = await _resolveRollbackFile();
    final applied = await backupService.applyRestore(
      envelope,
      safetyRollbackFile: rollbackFile,
      nowMs: clock.nowMs(),
      appVersion: _appVersion.versionName,
      isBangla: l10n.isBangla,
    );
    if (applied.isOk) {
      await nativeBridge.clearPendingNativeActions();
      await _reloadFromDb();
      await _refreshRollbackFlag();
      _safeNotify();
      await _syncPlatformSerialized();
    }
    return applied;
  }

  /// Restores the safety snapshot written right before the last `.medr` restore.
  Future<AppResult<void>> restoreFromRollback() => _enqueue(() async {
        final file = await _resolveRollbackFile();
        if (file == null || !await file.exists()) {
          return Err(
            AppError(
              AppErrorCode.backupCorrupt,
              l10n.isBangla
                  ? 'আগের সেভ করা কপি পাওয়া যায়নি।'
                  : 'No previous safety snapshot was found.',
            ),
          );
        }
        final bytes = await file.readAsBytes();
        final parsed = backupService.parseAndVerifyMedr(
          filename: 'pre_restore_rollback.medr',
          archiveBytes: bytes,
          isBangla: l10n.isBangla,
        );
        return parsed.when(
          err: (e) async => Err(e),
          ok: (env) => _restoreFromEnvelopeInner(env),
        );
      });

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
