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

  List<T> _safeMapRows<T>(
    List<Map<String, Object?>> rows,
    T Function(Map<String, Object?> row) mapper,
  ) {
    final result = <T>[];
    for (final row in rows) {
      final parsed = _safeMapOne(row, mapper);
      if (parsed != null) result.add(parsed);
    }
    return result;
  }

  T? _safeMapOne<T>(
    Map<String, Object?> row,
    T Function(Map<String, Object?> row) mapper,
  ) {
    try {
      return mapper(row);
    } on Object {
      // Skip corrupt SQLite rows without crashing startup or leaking sensitive data.
      return null;
    }
  }

  @override
  Future<List<Medicine>> getMedicines({bool includeDeleted = false}) async {
    final rows = await _db.query(
      'medicines',
      where: includeDeleted ? null : 'deleted_at_ms IS NULL',
      orderBy: 'sort_order ASC, created_at_ms ASC',
    );
    return _safeMapRows(rows, _medicineFromRow);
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
    return _safeMapOne(rows.first, _medicineFromRow);
  }

  @override
  Future<void> upsertMedicine(Medicine medicine) async {
    // CRITICAL: NEVER use ConflictAlgorithm.replace (`INSERT OR REPLACE`) on `medicines`!
    // SQLite executes DELETE + INSERT on conflict, which triggers `ON DELETE CASCADE`
    // and permanently wipes ALL `dose_logs` and `day_overrides` for that medicine.
    final row = _medicineToRow(medicine);
    await _db.transaction((txn) async {
      final updated = await txn.update(
        'medicines',
        row,
        where: 'id = ?',
        whereArgs: <Object?>[medicine.id],
      );
      if (updated == 0) {
        await txn.insert('medicines', row);
      }
    });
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
    return _safeMapRows(rows, _overrideFromRow);
  }

  @override
  Future<List<DayOverride>> getAllOverrides() async {
    final rows = await _db.query(
      'day_overrides',
      orderBy: 'override_date ASC, created_at_ms ASC',
    );
    return _safeMapRows(rows, _overrideFromRow);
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
        where: 'id = ? OR paired_override_id = ?',
        whereArgs: <Object?>[overrideId, overrideId],
      );
      if (pairId != null && pairId.isNotEmpty) {
        await txn.delete(
          'day_overrides',
          where: 'id = ? OR paired_override_id = ?',
          whereArgs: <Object?>[pairId, pairId],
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
    return _safeMapRows(rows, _logFromRow);
  }

  @override
  Future<List<DoseLog>> getAllLogs() async {
    final rows = await _db.query(
      'dose_logs',
      orderBy: 'scheduled_date ASC, scheduled_time ASC',
    );
    return _safeMapRows(rows, _logFromRow);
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
    return _safeMapOne(rows.first, _logFromRow);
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
        // Guard against replayed client_action_id conflicts after processed_native_actions pruning.
        if (log.clientActionId != null && log.clientActionId!.isNotEmpty) {
          final dupAction = await txn.query(
            'dose_logs',
            columns: <String>['id', 'medicine_id', 'scheduled_date', 'scheduled_time'],
            where: 'client_action_id = ?',
            whereArgs: <Object?>[log.clientActionId],
            limit: 1,
          );
          if (dupAction.isNotEmpty) {
            final row = dupAction.first;
            final sameInstance = row['medicine_id'] == log.medicineId &&
                row['scheduled_date'] == log.scheduledDate.iso &&
                row['scheduled_time'] == log.scheduledTime.iso;
            if (!sameInstance) continue;
          }
        }
        await txn.rawInsert(
          '''
INSERT INTO dose_logs (
  id, medicine_id, scheduled_date, scheduled_time, status,
  action_at_ms, snooze_until_ms, units_taken, source, client_action_id, revision, note
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
ON CONFLICT(medicine_id, scheduled_date, scheduled_time) DO UPDATE SET
  status = excluded.status,
  action_at_ms = excluded.action_at_ms,
  snooze_until_ms = excluded.snooze_until_ms,
  units_taken = excluded.units_taken,
  source = excluded.source,
  client_action_id = excluded.client_action_id,
  revision = excluded.revision,
  note = excluded.note
WHERE excluded.action_at_ms > dose_logs.action_at_ms
   OR (
     excluded.action_at_ms = dose_logs.action_at_ms
     AND excluded.revision >= dose_logs.revision
     AND NOT (dose_logs.status = 'taken' AND excluded.status = 'snoozed')
   )
''',
          <Object?>[
            log.id,
            log.medicineId,
            log.scheduledDate.iso,
            log.scheduledTime.iso,
            log.status.name,
            log.actionAtMs,
            log.snoozeUntilMs,
            log.unitsTaken,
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
  Future<DoseLog?> recordDoseWithStock({
    required DoseLog log,
    required double resolvedUnits,
    required bool adjustStock,
    required int nowMs,
  }) async {
    return _db.transaction((txn) async {
      final prevRows = await txn.query(
        'dose_logs',
        where: 'medicine_id = ? AND scheduled_date = ? AND scheduled_time = ?',
        whereArgs: <Object?>[log.medicineId, log.scheduledDate.iso, log.scheduledTime.iso],
        limit: 1,
      );
      final prev = prevRows.isEmpty ? null : _safeMapOne(prevRows.first, _logFromRow);
      final monotonicTs = prev != null && log.actionAtMs <= prev.actionAtMs
          ? prev.actionAtMs + 1
          : log.actionAtMs;
      final nextRevision = (prev?.revision ?? 0) + 1;

      await txn.rawInsert(
        '''
INSERT INTO dose_logs (
  id, medicine_id, scheduled_date, scheduled_time, status,
  action_at_ms, snooze_until_ms, units_taken, source, client_action_id, revision, note
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
ON CONFLICT(medicine_id, scheduled_date, scheduled_time) DO UPDATE SET
  status = excluded.status,
  action_at_ms = excluded.action_at_ms,
  snooze_until_ms = excluded.snooze_until_ms,
  units_taken = excluded.units_taken,
  source = excluded.source,
  client_action_id = excluded.client_action_id,
  revision = excluded.revision,
  note = excluded.note
''',
        <Object?>[
          prev?.id ?? log.id,
          log.medicineId,
          log.scheduledDate.iso,
          log.scheduledTime.iso,
          log.status.name,
          monotonicTs,
          log.snoozeUntilMs,
          log.unitsTaken,
          log.source.name,
          log.clientActionId,
          nextRevision,
          log.note,
        ],
      );

      if (adjustStock) {
        final medRows = await txn.query(
          'medicines',
          columns: <String>['stock_on_hand'],
          where: 'id = ?',
          whereArgs: <Object?>[log.medicineId],
          limit: 1,
        );
        if (medRows.isNotEmpty) {
          final currentStock = (medRows.first['stock_on_hand'] as num?)?.toDouble();
          if (currentStock != null) {
            final wasTaken = prev?.status == DoseLogStatus.taken;
            final isTaken = log.status == DoseLogStatus.taken;
            var delta = 0.0;
            if (!wasTaken && isTaken) {
              delta = -resolvedUnits;
            } else if (wasTaken && !isTaken) {
              delta = prev?.unitsTaken ?? resolvedUnits;
            }
            if (delta != 0.0) {
              final next = ((currentStock + delta) * 1000).round() / 1000.0;
              await txn.update(
                'medicines',
                <String, Object?>{
                  'stock_on_hand': next < 0 ? 0.0 : next,
                  'updated_at_ms': nowMs,
                },
                where: 'id = ?',
                whereArgs: <Object?>[log.medicineId],
              );
            }
          }
        }
      }
      return prev;
    });
  }

  @override
  Future<int> migrateSlotTimeHistory({
    required String medicineId,
    required Map<String, String> oldToNewTimeIso,
    DateKey? startDate,
    DateKey? endDate,
  }) async {
    if (oldToNewTimeIso.isEmpty) return 0;
    return _db.transaction((txn) async {
      var moved = 0;
      for (final entry in oldToNewTimeIso.entries) {
        final oldTime = entry.key;
        final newTime = entry.value;
        if (oldTime == newTime) continue;

        final logWhere = StringBuffer('medicine_id = ? AND scheduled_time = ?');
        final logArgs = <Object?>[medicineId, oldTime];
        if (startDate != null) {
          logWhere.write(' AND scheduled_date >= ?');
          logArgs.add(startDate.iso);
        }
        if (endDate != null) {
          logWhere.write(' AND scheduled_date <= ?');
          logArgs.add(endDate.iso);
        }

        final oldLogs = await txn.query(
          'dose_logs',
          where: logWhere.toString(),
          whereArgs: logArgs,
        );
        for (final row in oldLogs) {
          final dateIso = row['scheduled_date'] as String?;
          if (dateIso == null || dateIso.isEmpty) continue;
          final existing = await txn.query(
            'dose_logs',
            columns: <String>['id', 'action_at_ms'],
            where: 'medicine_id = ? AND scheduled_date = ? AND scheduled_time = ?',
            whereArgs: <Object?>[medicineId, dateIso, newTime],
            limit: 1,
          );
          if (existing.isEmpty) {
            await txn.update(
              'dose_logs',
              <String, Object?>{'scheduled_time': newTime},
              where: 'id = ?',
              whereArgs: <Object?>[row['id']],
            );
            moved++;
          } else {
            final existingTs = (existing.first['action_at_ms'] as num?)?.toInt() ?? 0;
            final oldTs = (row['action_at_ms'] as num?)?.toInt() ?? 0;
            if (oldTs > existingTs) {
              await txn.delete(
                'dose_logs',
                where: 'id = ?',
                whereArgs: <Object?>[existing.first['id']],
              );
              await txn.update(
                'dose_logs',
                <String, Object?>{'scheduled_time': newTime},
                where: 'id = ?',
                whereArgs: <Object?>[row['id']],
              );
              moved++;
            } else {
              await txn.delete(
                'dose_logs',
                where: 'id = ?',
                whereArgs: <Object?>[row['id']],
              );
            }
          }
        }

        final ovWhere = StringBuffer('medicine_id = ? AND time_key = ?');
        final ovArgs = <Object?>[medicineId, oldTime];
        if (startDate != null) {
          ovWhere.write(' AND override_date >= ?');
          ovArgs.add(startDate.iso);
        }
        if (endDate != null) {
          ovWhere.write(' AND override_date <= ?');
          ovArgs.add(endDate.iso);
        }

        // Preserve moved/skipped/extra day_overrides across in-place time edits too.
        moved += await txn.update(
          'day_overrides',
          <String, Object?>{'time_key': newTime},
          where: ovWhere.toString(),
          whereArgs: ovArgs,
        );
      }
      return moved;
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
            'units_taken': l.unitsTaken,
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
        'unit_type': m.effectiveUnitType.name,
        'meal_timing': m.mealTiming.name,
        'meal_timing_custom': m.mealTimingCustom,
        'notes': m.notes,
        'pill_shape': m.pillShape.name,
        'color_hex': m.colorHex,
        'photo_rel_path': m.photoRelPath,
        'recurrence_type': m.recurrenceType.name,
        'interval_days': m.intervalDays,
        'weekdays_mask': m.weekdaysMask,
        'cycle_on_days': m.cycleOnDays,
        'cycle_off_days': m.cycleOffDays,
        'monthly_days_json':
            m.monthlyDays == null ? null : jsonEncode(m.monthlyDays),
        'clamp_month_end': m.clampMonthEnd ? 1 : 0,
        'anchor_date': m.anchorDate.iso,
        'start_date': m.startDate.iso,
        'end_date': m.endDate?.iso,
        'end_mode': m.effectiveEndMode.name,
        'duration_days': m.durationDays,
        'total_quantity': m.totalQuantity,
        'units_per_dose': m.unitsPerDose,
        'is_paused': m.isPaused ? 1 : 0,
        'paused_from': m.pausedFrom?.iso,
        'dose_times_json': jsonEncode(m.doseTimes.map((t) => t.iso).toList()),
        'dose_slots_json': m.doseSlots == null
            ? null
            : jsonEncode(m.doseSlots!.map((s) => s.toJson()).toList()),
        'phases_json': m.phases == null
            ? null
            : jsonEncode(m.phases!.map((p) => p.toJson()).toList()),
        'stock_on_hand': m.stockOnHand,
        'stock_low_threshold': m.stockLowThreshold,
        'prescribed_by': m.prescribedBy,
        'condition_tag': m.conditionTag,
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
    final pillShape = PillShape.fromStorage(r['pill_shape'] as String?);
    final decodedTimes =
        jsonDecode(r['dose_times_json'] as String) as List<Object?>;
    final times = InputValidator.normalizeDoseTimes(
      decodedTimes
          .map((e) => TimeOfDayKey.tryParse(e?.toString()))
          .whereType<TimeOfDayKey>(),
    );

    List<DoseSlotConfig>? slots;
    final slotsJson = r['dose_slots_json'] as String?;
    if (slotsJson != null && slotsJson.isNotEmpty) {
      try {
        final raw = jsonDecode(slotsJson);
        if (raw is List) {
          final parsed = raw
              .whereType<Map<Object?, Object?>>()
              .map((e) => DoseSlotConfig.fromJson(e.cast<String, Object?>()))
              .toList();
          if (parsed.isNotEmpty) slots = DoseSlotConfig.normalize(parsed);
        }
      } on Object {
        slots = null;
      }
    }

    List<SchedulePhase>? phases;
    final phasesJson = r['phases_json'] as String?;
    if (phasesJson != null && phasesJson.isNotEmpty) {
      try {
        final raw = jsonDecode(phasesJson);
        if (raw is List) {
          final parsed = raw
              .whereType<Map<Object?, Object?>>()
              .map((e) => SchedulePhase.fromJson(e.cast<String, Object?>()))
              .toList();
          if (parsed.isNotEmpty) phases = parsed;
        }
      } on Object {
        phases = null;
      }
    }

    List<int>? monthlyDays;
    final monthlyJson = r['monthly_days_json'] as String?;
    if (monthlyJson != null && monthlyJson.isNotEmpty) {
      try {
        final raw = jsonDecode(monthlyJson);
        if (raw is List) {
          final parsed = raw
              .whereType<num>()
              .map((e) => e.toInt())
              .where((d) => d >= 1 && d <= 31)
              .toSet()
              .toList()
            ..sort();
          if (parsed.isNotEmpty) monthlyDays = parsed;
        }
      } on Object {
        monthlyDays = null;
      }
    }

    return Medicine(
      id: r['id'] as String,
      name: r['name'] as String,
      dosageLabel: r['dosage_label'] as String? ?? '',
      unitType: UnitType.fromStorage(
        r['unit_type'] as String?,
        fallbackShape: pillShape,
      ),
      mealTiming: MealTiming.fromStorage(r['meal_timing'] as String?),
      mealTimingCustom: r['meal_timing_custom'] as String? ?? '',
      notes: r['notes'] as String? ?? '',
      pillShape: pillShape,
      colorHex: (r['color_hex'] as num).toInt(),
      photoRelPath: r['photo_rel_path'] as String?,
      recurrenceType:
          RecurrenceType.fromStorage(r['recurrence_type'] as String?),
      intervalDays: (r['interval_days'] as num).toInt(),
      weekdaysMask: (r['weekdays_mask'] as num).toInt(),
      cycleOnDays: (r['cycle_on_days'] as num?)?.toInt(),
      cycleOffDays: (r['cycle_off_days'] as num?)?.toInt(),
      monthlyDays: monthlyDays,
      clampMonthEnd: ((r['clamp_month_end'] as num?)?.toInt() ?? 1) == 1,
      anchorDate: DateKey.parse(r['anchor_date'] as String),
      startDate: DateKey.parse(r['start_date'] as String),
      endDate: DateKey.tryParse(r['end_date'] as String?),
      endMode: CourseEndMode.fromStorage(
        r['end_mode'] as String?,
        hasEndDate: r['end_date'] != null,
      ),
      durationDays: (r['duration_days'] as num?)?.toInt(),
      totalQuantity: (r['total_quantity'] as num?)?.toDouble(),
      unitsPerDose: ((r['units_per_dose'] as num?)?.toDouble() ?? 1.0) > 0
          ? ((r['units_per_dose'] as num?)?.toDouble() ?? 1.0)
          : 1.0,
      isPaused: (r['is_paused'] as num).toInt() == 1,
      pausedFrom: DateKey.tryParse(r['paused_from'] as String?),
      doseTimes: slots != null
          ? slots.map((s) => s.time).toList()
          : (times.isEmpty ? <TimeOfDayKey>[TimeOfDayKey(9, 0)] : times),
      doseSlots: slots,
      phases: phases,
      stockOnHand: (r['stock_on_hand'] as num?)?.toDouble(),
      stockLowThreshold: (r['stock_low_threshold'] as num?)?.toDouble(),
      prescribedBy: r['prescribed_by'] as String? ?? '',
      conditionTag: r['condition_tag'] as String? ?? '',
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
        unitsTaken: (r['units_taken'] as num?)?.toDouble(),
        source: DoseActionSource.fromStorage(r['source'] as String?),
        clientActionId: r['client_action_id'] as String?,
        revision: (r['revision'] as num).toInt(),
        note: r['note'] as String? ?? '',
      );
}
