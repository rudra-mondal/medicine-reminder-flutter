/// Versioned SQLite DDL statements and integrity constraints.
abstract final class DbSchema {
  static const String databaseName = 'medicine_reminder.db';
  static const int currentVersion = 3;

  static const String createMedicines = '''
CREATE TABLE IF NOT EXISTS medicines (
  id TEXT PRIMARY KEY NOT NULL,
  name TEXT NOT NULL,
  dosage_label TEXT NOT NULL DEFAULT '',
  unit_type TEXT NOT NULL DEFAULT 'tablet',
  meal_timing TEXT NOT NULL DEFAULT 'anytime',
  meal_timing_custom TEXT NOT NULL DEFAULT '',
  notes TEXT NOT NULL DEFAULT '',
  pill_shape TEXT NOT NULL DEFAULT 'capsule',
  color_hex INTEGER NOT NULL,
  photo_rel_path TEXT,
  recurrence_type TEXT NOT NULL CHECK (recurrence_type IN ('daily','everyNDays','specificWeekdays','cycleOnOff','monthlyDays')),
  interval_days INTEGER NOT NULL DEFAULT 2 CHECK (interval_days BETWEEN 1 AND 365),
  weekdays_mask INTEGER NOT NULL DEFAULT 0 CHECK (weekdays_mask BETWEEN 0 AND 127),
  cycle_on_days INTEGER CHECK (cycle_on_days IS NULL OR cycle_on_days >= 1),
  cycle_off_days INTEGER CHECK (cycle_off_days IS NULL OR cycle_off_days >= 1),
  monthly_days_json TEXT,
  clamp_month_end INTEGER NOT NULL DEFAULT 1 CHECK (clamp_month_end IN (0,1)),
  anchor_date TEXT NOT NULL,
  start_date TEXT NOT NULL,
  end_date TEXT CHECK (end_date IS NULL OR end_date >= start_date),
  end_mode TEXT NOT NULL DEFAULT 'never' CHECK (end_mode IN ('never','date','durationDays','quantity')),
  duration_days INTEGER CHECK (duration_days IS NULL OR duration_days >= 1),
  total_quantity REAL CHECK (total_quantity IS NULL OR total_quantity > 0),
  units_per_dose REAL NOT NULL DEFAULT 1.0 CHECK (units_per_dose > 0),
  is_paused INTEGER NOT NULL DEFAULT 0 CHECK (is_paused IN (0,1)),
  paused_from TEXT,
  dose_times_json TEXT NOT NULL,
  dose_slots_json TEXT,
  phases_json TEXT,
  stock_on_hand REAL CHECK (stock_on_hand IS NULL OR stock_on_hand >= 0),
  stock_low_threshold REAL CHECK (stock_low_threshold IS NULL OR stock_low_threshold >= 0),
  prescribed_by TEXT NOT NULL DEFAULT '',
  condition_tag TEXT NOT NULL DEFAULT '',
  notify_standard INTEGER NOT NULL DEFAULT 1 CHECK (notify_standard IN (0,1)),
  notify_full_screen INTEGER NOT NULL DEFAULT 0 CHECK (notify_full_screen IN (0,1)),
  notify_persistent INTEGER NOT NULL DEFAULT 0 CHECK (notify_persistent IN (0,1)),
  notify_auto_nag INTEGER NOT NULL DEFAULT 1 CHECK (notify_auto_nag IN (0,1)),
  nag_interval_minutes INTEGER NOT NULL DEFAULT 15 CHECK (nag_interval_minutes BETWEEN 5 AND 120),
  nag_max_repeats INTEGER NOT NULL DEFAULT 6 CHECK (nag_max_repeats BETWEEN 0 AND 12),
  snooze_minutes INTEGER NOT NULL DEFAULT 15 CHECK (snooze_minutes BETWEEN 5 AND 120),
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at_ms INTEGER NOT NULL,
  updated_at_ms INTEGER NOT NULL,
  deleted_at_ms INTEGER
);
''';

  static const String createDayOverrides = '''
CREATE TABLE IF NOT EXISTS day_overrides (
  id TEXT PRIMARY KEY NOT NULL,
  medicine_id TEXT NOT NULL,
  override_date TEXT NOT NULL,
  time_key TEXT,
  override_type TEXT NOT NULL CHECK (override_type IN ('skipDay','extraDose','shiftOut','shiftIn')),
  paired_override_id TEXT,
  linked_date TEXT,
  units_amount REAL CHECK (units_amount IS NULL OR units_amount > 0),
  note TEXT NOT NULL DEFAULT '',
  created_at_ms INTEGER NOT NULL,
  FOREIGN KEY (medicine_id) REFERENCES medicines(id) ON DELETE CASCADE
);
''';

  static const String createDoseLogs = '''
CREATE TABLE IF NOT EXISTS dose_logs (
  id TEXT PRIMARY KEY NOT NULL,
  medicine_id TEXT NOT NULL,
  scheduled_date TEXT NOT NULL,
  scheduled_time TEXT NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('taken','skipped','snoozed','undone')),
  action_at_ms INTEGER NOT NULL,
  snooze_until_ms INTEGER,
  units_taken REAL CHECK (units_taken IS NULL OR units_taken > 0),
  source TEXT NOT NULL CHECK (source IN ('app','calendar','notification','widget','alarm')),
  client_action_id TEXT UNIQUE,
  revision INTEGER NOT NULL DEFAULT 1,
  note TEXT NOT NULL DEFAULT '',
  UNIQUE (medicine_id, scheduled_date, scheduled_time),
  FOREIGN KEY (medicine_id) REFERENCES medicines(id) ON DELETE CASCADE
);
''';

  static const String createAppSettings = '''
CREATE TABLE IF NOT EXISTS app_settings (
  key TEXT PRIMARY KEY NOT NULL,
  value_json TEXT NOT NULL
);
''';

  static const String createProcessedNativeActions = '''
CREATE TABLE IF NOT EXISTS processed_native_actions (
  action_id TEXT PRIMARY KEY NOT NULL,
  processed_at_ms INTEGER NOT NULL
);
''';

  static const List<String> indexes = <String>[
    'CREATE INDEX IF NOT EXISTS idx_overrides_date ON day_overrides(override_date);',
    'CREATE INDEX IF NOT EXISTS idx_overrides_med_date ON day_overrides(medicine_id, override_date);',
    'CREATE INDEX IF NOT EXISTS idx_overrides_pair ON day_overrides(paired_override_id);',
    'CREATE INDEX IF NOT EXISTS idx_logs_date_med ON dose_logs(scheduled_date, medicine_id);',
    'CREATE INDEX IF NOT EXISTS idx_logs_med ON dose_logs(medicine_id);',
    'CREATE INDEX IF NOT EXISTS idx_processed_ts ON processed_native_actions(processed_at_ms);',
  ];

  static Future<void> migrateV1ToV2(dynamic db) async {
    final medCols = await db.rawQuery('PRAGMA table_info(medicines);') as List<Object?>;
    bool hasMedCol(String name) =>
        medCols.any((Object? r) => r is Map && r['name'] == name);
    if (!hasMedCol('end_mode')) {
      await db.execute(
        "ALTER TABLE medicines ADD COLUMN end_mode TEXT NOT NULL DEFAULT 'never' CHECK (end_mode IN ('never','date','quantity'));",
      );
    }
    if (!hasMedCol('total_quantity')) {
      await db.execute(
        'ALTER TABLE medicines ADD COLUMN total_quantity REAL CHECK (total_quantity IS NULL OR total_quantity > 0);',
      );
    }
    if (!hasMedCol('units_per_dose')) {
      await db.execute(
        'ALTER TABLE medicines ADD COLUMN units_per_dose REAL NOT NULL DEFAULT 1.0 CHECK (units_per_dose > 0);',
      );
    }
    final ovTables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'day_overrides';",
    ) as List<Object?>;
    if (ovTables.isNotEmpty) {
      final ovCols =
          await db.rawQuery('PRAGMA table_info(day_overrides);') as List<Object?>;
      if (!ovCols.any((Object? r) => r is Map && r['name'] == 'units_amount')) {
        await db.execute(
          'ALTER TABLE day_overrides ADD COLUMN units_amount REAL CHECK (units_amount IS NULL OR units_amount > 0);',
        );
      }
    }
    await db.execute(
      "UPDATE medicines SET end_mode = 'date' WHERE end_date IS NOT NULL;",
    );
  }

  /// Lossless table rebuild expanding `medicines` CHECK constraints & adding flexible v3 columns.
  ///
  /// IMPORTANT: Caller (`AppDatabase.openAtPath`) MUST disable `PRAGMA foreign_keys = OFF`
  /// in `onConfigure` (outside sqflite's upgrade transaction) so dropping old `medicines`
  /// does NOT cascade-delete `dose_logs` or `day_overrides`, then re-enable in `onOpen`.
  static Future<void> migrateV2ToV3(dynamic db) async {
    final fkRows = await db.rawQuery('PRAGMA foreign_keys;') as List<Object?>;
    final fkVal = fkRows.isNotEmpty && fkRows.first is Map
        ? (fkRows.first as Map).values.first
        : null;
    if (fkVal == 1 || fkVal == true) {
      throw StateError(
        'Refusing to rebuild medicines table while PRAGMA foreign_keys is ON (would cascade-delete history).',
      );
    }
    await db.execute('DROP TABLE IF EXISTS medicines_v3;');
    await db.execute(
      createMedicines.replaceFirst('CREATE TABLE IF NOT EXISTS medicines', 'CREATE TABLE medicines_v3'),
    );
    await db.execute('''
INSERT INTO medicines_v3 (
  id, name, dosage_label, meal_timing, meal_timing_custom, notes,
  pill_shape, color_hex, photo_rel_path, recurrence_type, interval_days,
  weekdays_mask, anchor_date, start_date, end_date, end_mode,
  total_quantity, units_per_dose, is_paused, paused_from, dose_times_json,
  notify_standard, notify_full_screen, notify_persistent, notify_auto_nag,
  nag_interval_minutes, nag_max_repeats, snooze_minutes,
  sort_order, created_at_ms, updated_at_ms, deleted_at_ms
)
SELECT
  id, name, dosage_label, meal_timing, meal_timing_custom, notes,
  pill_shape, color_hex, photo_rel_path, recurrence_type, interval_days,
  weekdays_mask, anchor_date, start_date, end_date, end_mode,
  total_quantity, units_per_dose, is_paused, paused_from, dose_times_json,
  notify_standard, notify_full_screen, notify_persistent, notify_auto_nag,
  nag_interval_minutes, nag_max_repeats, snooze_minutes,
  sort_order, created_at_ms, updated_at_ms, deleted_at_ms
FROM medicines;
''');
    await db.execute('DROP TABLE medicines;');
    await db.execute('ALTER TABLE medicines_v3 RENAME TO medicines;');

    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'dose_logs';",
    ) as List<Object?>;
    if (tables.isNotEmpty) {
      final cols = await db.rawQuery('PRAGMA table_info(dose_logs);') as List<Object?>;
      final hasUnitsTaken =
          cols.any((Object? row) => row is Map && row['name'] == 'units_taken');
      if (!hasUnitsTaken) {
        await db.execute(
          'ALTER TABLE dose_logs ADD COLUMN units_taken REAL CHECK (units_taken IS NULL OR units_taken > 0);',
        );
      }
    }
  }

  static Future<void> createAll(dynamic db) async {
    await db.execute(createMedicines);
    await db.execute(createDayOverrides);
    await db.execute(createDoseLogs);
    await db.execute(createAppSettings);
    await db.execute(createProcessedNativeActions);
    for (final idx in indexes) {
      await db.execute(idx);
    }
  }
}
