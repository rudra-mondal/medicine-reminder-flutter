import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import '../../core/security/input_validator.dart';
import '../../core/time/date_key.dart';
import '../../core/time/time_of_day_key.dart';
import '../../domain/models/app_settings.dart';
import '../../domain/models/day_override.dart';
import '../../domain/models/dose_log.dart';
import '../../domain/models/medicine.dart';
import '../../domain/repositories/medicine_repository.dart';

/// Production ACID SQLite implementation of [MedicineRepository].
class SqliteMedicineRepository implements MedicineRepository {
  SqliteMedicineRepository(this._db);

  final Database _db;
  static const String _settingsRowKey = 'app_settings_v1';

  @override
  Future<List<Medicine>> getMedicines({bool includeDeleted = false}) async {
    final rows = await _db.query(
      'medicines',
      where: includeDeleted ? null : 'deleted_at_ms IS NULL',
      orderBy: 'sort_order ASC, created_at_ms ASC',
    );
    return rows.map(_medicineFromRow).toList();
  }

  @override
  Future<Medicine?> getMedicineById(String id) async {
    final rows = await _db.query(
      'medicines',
      where: 'id = ?',
      whereArgs: <Object?>[id],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _medicineFromRow(rows.first);
  }

  @override
  Future<void> upsertMedicine(Medicine medicine) async {
    await _db.insert(
      'medicines',
      _medicineToRow(medicine),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> softDeleteMedicine(String id, int deletedAtMs) async {
    await _db.update(
      'medicines',
      <String, Object?>{
        'deleted_at_ms': deletedAtMs,
        'updated_at_ms': deletedAtMs,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  @override
  Future<void> restoreMedicine(String id, int updatedAtMs) async {
    await _db.update(
      'medicines',
      <String, Object?>{
        'deleted_at_ms': null,
        'updated_at_ms': updatedAtMs,
      },
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  @override
  Future<void> hardDeleteMedicine(String id) async {
    await _db.delete(
      'medicines',
      where: 'id = ?',
      whereArgs: <Object?>[id],
    );
  }

  @override
  Future<List<DayOverride>> getOverridesInRange(
    DateKey start,
    DateKey end,
  ) async {
    final rows = await _db.query(
      'day_overrides',
      where: 'override_date >= ? AND override_date <= ?',
      whereArgs: <Object?>[start.iso, end.iso],
      orderBy: 'override_date ASC, created_at_ms ASC',
    );
    return rows.map(_overrideFromRow).toList();
  }

  @override
  Future<List<DayOverride>> getAllOverrides() async {
    final rows = await _db.query(
      'day_overrides',
      orderBy: 'override_date ASC, created_at_ms ASC',
    );
    return rows.map(_overrideFromRow).toList();
  }

  @override
  Future<void> upsertOverrides(List<DayOverride> overrides) async {
    if (overrides.isEmpty) return;
    await _db.transaction((txn) async {
      final batch = txn.batch();
      for (final ov in overrides) {
        batch.insert(
          'day_overrides',
          _overrideToRow(ov),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  @override
  Future<void> deleteOverrideAndPair(String overrideId) async {
    await _db.transaction((txn) async {
      final rows = await txn.query(
        'day_overrides',
        columns: <String>['id', 'paired_override_id'],
        where: 'id = ?',
        whereArgs: <Object?>[overrideId],
        limit: 1,
      );
      if (rows.isEmpty) return;
      final pairId = rows.first['paired_override_id'] as String?;
      await txn.delete(
        'day_overrides',
        where: 'id = ?',
        whereArgs: <Object?>[overrideId],
      );
      if (pairId != null && pairId.isNotEmpty) {
        await txn.delete(
          'day_overrides',
          where: 'id = ?',
          whereArgs: <Object?>[pairId],
        );
      }
    });
  }

  @override
  Future<List<DoseLog>> getLogsInRange(DateKey start, DateKey end) async {
    final rows = await _db.query(
      'dose_logs',
      where: 'scheduled_date >= ? AND scheduled_date <= ?',
      whereArgs: <Object?>[start.iso, end.iso],
      orderBy: 'scheduled_date ASC, scheduled_time ASC',
    );
    return rows.map(_logFromRow).toList();
  }

  @override
  Future<List<DoseLog>> getAllLogs() async {
    final rows = await _db.query(
      'dose_logs',
      orderBy: 'scheduled_date ASC, scheduled_time ASC',
    );
    return rows.map(_logFromRow).toList();
  }

  @override
  Future<DoseLog?> getLogForInstance(
    String medicineId,
    DateKey date,
    String timeIso,
  ) async {
    final rows = await _db.query(
      'dose_logs',
      where: 'medicine_id = ? AND scheduled_date = ? AND scheduled_time = ?',
      whereArgs: <Object?>[medicineId, date.iso, timeIso],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return _logFromRow(rows.first);
  }

  @override
  Future<void> upsertLog(DoseLog log) async {
    await upsertLogsBatch(<DoseLog>[log]);
  }

  @override
  Future<void> upsertLogsBatch(List<DoseLog> logs) async {
    if (logs.isEmpty) return;
    await _db.transaction((txn) async {
      for (final log in logs) {
        await txn.rawInsert(
          '''
INSERT INTO dose_logs (
  id, medicine_id, scheduled_date, scheduled_time, status,
  action_at_ms, snooze_until_ms, source, client_action_id, revision, note
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
ON CONFLICT(medicine_id, scheduled_date, scheduled_time) DO UPDATE SET
  status = excluded.status,
  action_at_ms = excluded.action_at_ms,
  snooze_until_ms = excluded.snooze_until_ms,
  source = excluded.source,
  client_action_id = excluded.client_action_id,
  revision = excluded.revision,
  note = excluded.note
WHERE excluded.action_at_ms >= dose_logs.action_at_ms
''',
          <Object?>[
            log.id,
            log.medicineId,
            log.scheduledDate.iso,
            log.scheduledTime.iso,
            log.status.name,
            log.actionAtMs,
            log.snoozeUntilMs,
            log.source.name,
            log.clientActionId,
            log.revision,
            log.note,
          ],
        );
      }
    });
  }

  @override
  Future<bool> isNativeActionProcessed(String actionId) async {
    final rows = await _db.query(
      'processed_native_actions',
      columns: <String>['action_id'],
      where: 'action_id = ?',
      whereArgs: <Object?>[actionId],
      limit: 1,
    );
    return rows.isNotEmpty;
  }

  @override
  Future<void> markNativeActionsProcessed(
    List<String> actionIds,
    int processedAtMs,
  ) async {
    if (actionIds.isEmpty) return;
    await _db.transaction((txn) async {
      final batch = txn.batch();
      for (final id in actionIds) {
        batch.insert(
          'processed_native_actions',
          <String, Object?>{
            'action_id': id,
            'processed_at_ms': processedAtMs,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
      await batch.commit(noResult: true);
    });
  }

  @override
  Future<void> pruneProcessedActionsOlderThan(int cutoffMs) async {
    await _db.delete(
      'processed_native_actions',
      where: 'processed_at_ms < ?',
      whereArgs: <Object?>[cutoffMs],
    );
  }

  @override
  Future<AppSettings> getSettings() async {
    final rows = await _db.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: <Object?>[_settingsRowKey],
      limit: 1,
    );
    if (rows.isEmpty) return const AppSettings();
    try {
      final decoded = jsonDecode(rows.first['value_json'] as String);
      if (decoded is Map<String, Object?>) {
        return AppSettings.fromJson(decoded);
      }
      if (decoded is Map) {
        return AppSettings.fromJson(decoded.cast<String, Object?>());
      }
    } on Object {
      // Safe fallback to default settings if corrupt.
    }
    return const AppSettings();
  }

  @override
  Future<void> saveSettings(AppSettings settings) async {
    await _db.insert(
      'app_settings',
      <String, Object?>{
        'key': _settingsRowKey,
        'value_json': jsonEncode(settings.toJson()),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  @override
  Future<void> replaceAllData({
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required AppSettings settings,
  }) async {
    await _db.transaction((txn) async {
      await txn.delete('dose_logs');
      await txn.delete('day_overrides');
      await txn.delete('medicines');

      final batch = txn.batch();
      for (final m in medicines) {
        batch.insert('medicines', _medicineToRow(m));
      }
      for (final o in overrides) {
        batch.insert('day_overrides', _overrideToRow(o));
      }
      for (final l in logs) {
        batch.insert(
          'dose_logs',
          <String, Object?>{
            'id': l.id,
            'medicine_id': l.medicineId,
            'scheduled_date': l.scheduledDate.iso,
            'scheduled_time': l.scheduledTime.iso,
            'status': l.status.name,
            'action_at_ms': l.actionAtMs,
            'snooze_until_ms': l.snoozeUntilMs,
            'source': l.source.name,
            'client_action_id': l.clientActionId,
            'revision': l.revision,
            'note': l.note,
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      batch.insert(
        'app_settings',
        <String, Object?>{
          'key': _settingsRowKey,
          'value_json': jsonEncode(settings.toJson()),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      await batch.commit(noResult: true);
    });
  }

  Map<String, Object?> _medicineToRow(Medicine m) => <String, Object?>{
        'id': m.id,
        'name': m.name,
        'dosage_label': m.dosageLabel,
        'meal_timing': m.mealTiming.name,
        'meal_timing_custom': m.mealTimingCustom,
        'notes': m.notes,
        'pill_shape': m.pillShape.name,
        'color_hex': m.colorHex,
        'photo_rel_path': m.photoRelPath,
        'recurrence_type': m.recurrenceType.name,
        'interval_days': m.intervalDays,
        'weekdays_mask': m.weekdaysMask,
        'anchor_date': m.anchorDate.iso,
        'start_date': m.startDate.iso,
        'end_date': m.endDate?.iso,
        'end_mode': m.effectiveEndMode.name,
        'total_quantity': m.totalQuantity,
        'units_per_dose': m.unitsPerDose,
        'is_paused': m.isPaused ? 1 : 0,
        'paused_from': m.pausedFrom?.iso,
        'dose_times_json': jsonEncode(m.doseTimes.map((t) => t.iso).toList()),
        'notify_standard': m.alertPolicy.notifyStandard ? 1 : 0,
        'notify_full_screen': m.alertPolicy.notifyFullScreen ? 1 : 0,
        'notify_persistent': m.alertPolicy.notifyPersistent ? 1 : 0,
        'notify_auto_nag': m.alertPolicy.notifyAutoNag ? 1 : 0,
        'nag_interval_minutes': m.alertPolicy.nagIntervalMinutes,
        'nag_max_repeats': m.alertPolicy.nagMaxRepeats,
        'snooze_minutes': m.alertPolicy.snoozeMinutes,
        'sort_order': m.sortOrder,
        'created_at_ms': m.createdAtMs,
        'updated_at_ms': m.updatedAtMs,
        'deleted_at_ms': m.deletedAtMs,
      };

  Medicine _medicineFromRow(Map<String, Object?> r) {
    final decodedTimes = jsonDecode(r['dose_times_json'] as String) as List<Object?>;
    final times = InputValidator.normalizeDoseTimes(
      decodedTimes
          .map((e) => TimeOfDayKey.tryParse(e?.toString()))
          .whereType<TimeOfDayKey>(),
    );
    return Medicine(
      id: r['id'] as String,
      name: r['name'] as String,
      dosageLabel: r['dosage_label'] as String? ?? '',
      mealTiming: MealTiming.fromStorage(r['meal_timing'] as String?),
      mealTimingCustom: r['meal_timing_custom'] as String? ?? '',
      notes: r['notes'] as String? ?? '',
      pillShape: PillShape.fromStorage(r['pill_shape'] as String?),
      colorHex: (r['color_hex'] as num).toInt(),
      photoRelPath: r['photo_rel_path'] as String?,
      recurrenceType: RecurrenceType.fromStorage(r['recurrence_type'] as String?),
      intervalDays: (r['interval_days'] as num).toInt(),
      weekdaysMask: (r['weekdays_mask'] as num).toInt(),
      anchorDate: DateKey.parse(r['anchor_date'] as String),
      startDate: DateKey.parse(r['start_date'] as String),
      endDate: DateKey.tryParse(r['end_date'] as String?),
      endMode: CourseEndMode.fromStorage(
        r['end_mode'] as String?,
        hasEndDate: r['end_date'] != null,
      ),
      totalQuantity: (r['total_quantity'] as num?)?.toDouble(),
      unitsPerDose: ((r['units_per_dose'] as num?)?.toDouble() ?? 1.0) > 0
          ? ((r['units_per_dose'] as num?)?.toDouble() ?? 1.0)
          : 1.0,
      isPaused: (r['is_paused'] as num).toInt() == 1,
      pausedFrom: DateKey.tryParse(r['paused_from'] as String?),
      doseTimes: times.isEmpty ? <TimeOfDayKey>[TimeOfDayKey(8, 0)] : times,
      alertPolicy: AlertPolicy(
        notifyStandard: (r['notify_standard'] as num).toInt() == 1,
        notifyFullScreen: (r['notify_full_screen'] as num).toInt() == 1,
        notifyPersistent: (r['notify_persistent'] as num).toInt() == 1,
        notifyAutoNag: (r['notify_auto_nag'] as num).toInt() == 1,
        nagIntervalMinutes: (r['nag_interval_minutes'] as num).toInt(),
        nagMaxRepeats: (r['nag_max_repeats'] as num).toInt(),
        snoozeMinutes: (r['snooze_minutes'] as num).toInt(),
      ),
      sortOrder: (r['sort_order'] as num).toInt(),
      createdAtMs: (r['created_at_ms'] as num).toInt(),
      updatedAtMs: (r['updated_at_ms'] as num).toInt(),
      deletedAtMs: (r['deleted_at_ms'] as num?)?.toInt(),
    );
  }

  Map<String, Object?> _overrideToRow(DayOverride o) => <String, Object?>{
        'id': o.id,
        'medicine_id': o.medicineId,
        'override_date': o.overrideDate.iso,
        'time_key': o.timeKey?.iso,
        'override_type': o.overrideType.name,
        'paired_override_id': o.pairedOverrideId,
        'linked_date': o.linkedDate?.iso,
        'units_amount': o.unitsAmount,
        'note': o.note,
        'created_at_ms': o.createdAtMs,
      };

  DayOverride _overrideFromRow(Map<String, Object?> r) => DayOverride(
        id: r['id'] as String,
        medicineId: r['medicine_id'] as String,
        overrideDate: DateKey.parse(r['override_date'] as String),
        timeKey: TimeOfDayKey.tryParse(r['time_key'] as String?),
        overrideType: DayOverrideType.fromStorage(r['override_type'] as String?),
        pairedOverrideId: r['paired_override_id'] as String?,
        linkedDate: DateKey.tryParse(r['linked_date'] as String?),
        unitsAmount: (r['units_amount'] as num?)?.toDouble(),
        note: r['note'] as String? ?? '',
        createdAtMs: (r['created_at_ms'] as num).toInt(),
      );

  DoseLog _logFromRow(Map<String, Object?> r) => DoseLog(
        id: r['id'] as String,
        medicineId: r['medicine_id'] as String,
        scheduledDate: DateKey.parse(r['scheduled_date'] as String),
        scheduledTime: TimeOfDayKey.parse(r['scheduled_time'] as String),
        status: DoseLogStatus.fromStorage(r['status'] as String?),
        actionAtMs: (r['action_at_ms'] as num).toInt(),
        snoozeUntilMs: (r['snooze_until_ms'] as num?)?.toInt(),
        source: DoseActionSource.fromStorage(r['source'] as String?),
        clientActionId: r['client_action_id'] as String?,
        revision: (r['revision'] as num).toInt(),
        note: r['note'] as String? ?? '',
      );
}
