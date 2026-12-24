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
