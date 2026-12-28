import '../../core/time/date_key.dart';
import '../models/app_settings.dart';
import '../models/day_override.dart';
import '../models/dose_log.dart';
import '../models/medicine.dart';

/// Abstract persistence layer enabling SQLite in production and in-memory in tests.
abstract class MedicineRepository {
  Future<List<Medicine>> getMedicines({bool includeDeleted = false});
  Future<Medicine?> getMedicineById(String id);
  Future<void> upsertMedicine(Medicine medicine);
  Future<void> softDeleteMedicine(String id, int deletedAtMs);
  Future<void> restoreMedicine(String id, int updatedAtMs);
  Future<void> hardDeleteMedicine(String id);

  Future<List<DayOverride>> getOverridesInRange(DateKey start, DateKey end);
  Future<List<DayOverride>> getAllOverrides();
  Future<void> upsertOverrides(List<DayOverride> overrides);
  Future<void> deleteOverrideAndPair(String overrideId);

  Future<List<DoseLog>> getLogsInRange(DateKey start, DateKey end);
  Future<List<DoseLog>> getAllLogs();
  Future<DoseLog?> getLogForInstance(
    String medicineId,
    DateKey date,
    String timeIso,
  );
  Future<void> upsertLog(DoseLog log);
  Future<void> upsertLogsBatch(List<DoseLog> logs);

  /// Atomically upserts [log] and applies any pharmacy `stock_on_hand` delta in one transaction.
  Future<DoseLog?> recordDoseWithStock({
    required DoseLog log,
    required double resolvedUnits,
    required bool adjustStock,
    required int nowMs,
  });

  /// Migrates historical `dose_logs` and `day_overrides` keyed to changed dose times in place.
  /// When [startDate] / [endDate] are provided, only rows inside that inclusive date range are migrated.
  Future<int> migrateSlotTimeHistory({
    required String medicineId,
    required Map<String, String> oldToNewTimeIso,
    DateKey? startDate,
    DateKey? endDate,
  });

  Future<bool> isNativeActionProcessed(String actionId);
  Future<void> markNativeActionsProcessed(
    List<String> actionIds,
    int processedAtMs,
  );
  Future<void> pruneProcessedActionsOlderThan(int cutoffMs);

  Future<AppSettings> getSettings();
  Future<void> saveSettings(AppSettings settings);

  /// Atomically replaces all data during a validated backup restore.
  Future<void> replaceAllData({
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required AppSettings settings,
  });
}
