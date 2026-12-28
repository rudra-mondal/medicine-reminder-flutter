import 'package:medicine_reminder/core/time/date_key.dart';
import 'package:medicine_reminder/core/time/time_of_day_key.dart';
import 'package:medicine_reminder/domain/models/app_settings.dart';
import 'package:medicine_reminder/domain/models/day_override.dart';
import 'package:medicine_reminder/domain/models/dose_log.dart';
import 'package:medicine_reminder/domain/models/medicine.dart';
import 'package:medicine_reminder/domain/repositories/medicine_repository.dart';

class InMemoryMedicineRepository implements MedicineRepository {
  final Map<String, Medicine> _medicines = <String, Medicine>{};
  final Map<String, DayOverride> _overrides = <String, DayOverride>{};
  final Map<String, DoseLog> _logs = <String, DoseLog>{};
  final Map<String, int> _processedActions = <String, int>{};
  AppSettings _settings = const AppSettings();

  @override
  Future<List<Medicine>> getMedicines({bool includeDeleted = false}) async {
    final list = _medicines.values
        .where((m) => includeDeleted || !m.isDeleted)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return list;
  }

  @override
  Future<Medicine?> getMedicineById(String id) async => _medicines[id];

  @override
  Future<void> upsertMedicine(Medicine medicine) async {
    _medicines[medicine.id] = medicine;
  }

  @override
  Future<void> softDeleteMedicine(String id, int deletedAtMs) async {
    final m = _medicines[id];
    if (m != null) {
      _medicines[id] = m.copyWith(deletedAtMs: deletedAtMs, updatedAtMs: deletedAtMs);
    }
  }

  @override
  Future<void> restoreMedicine(String id, int updatedAtMs) async {
    final m = _medicines[id];
    if (m != null) {
      _medicines[id] = m.copyWith(clearDeletedAt: true, updatedAtMs: updatedAtMs);
    }
  }

  @override
  Future<void> hardDeleteMedicine(String id) async {
    _medicines.remove(id);
    _overrides.removeWhere((_, o) => o.medicineId == id);
    _logs.removeWhere((_, l) => l.medicineId == id);
  }

  @override
  Future<List<DayOverride>> getOverridesInRange(DateKey start, DateKey end) async {
    return _overrides.values
        .where((o) =>
            o.overrideDate.isOnOrAfter(start) && o.overrideDate.isOnOrBefore(end))
        .toList();
  }

  @override
  Future<List<DayOverride>> getAllOverrides() async => _overrides.values.toList();

  @override
  Future<void> upsertOverrides(List<DayOverride> overrides) async {
    for (final o in overrides) {
      _overrides[o.id] = o;
    }
  }

  @override
  Future<void> deleteOverrideAndPair(String overrideId) async {
    final target = _overrides.remove(overrideId);
    final pairId = target?.pairedOverrideId;
    if (pairId != null) _overrides.remove(pairId);
  }

  @override
  Future<List<DoseLog>> getLogsInRange(DateKey start, DateKey end) async {
    return _logs.values
        .where((l) =>
            l.scheduledDate.isOnOrAfter(start) && l.scheduledDate.isOnOrBefore(end))
        .toList();
  }

  @override
  Future<List<DoseLog>> getAllLogs() async => _logs.values.toList();

  @override
  Future<DoseLog?> getLogForInstance(
    String medicineId,
    DateKey date,
    String timeIso,
  ) async =>
      _logs['$medicineId|${date.iso}|$timeIso'];

  @override
  Future<void> upsertLog(DoseLog log) async {
    final prev = _logs[log.instanceKey];
    if (prev == null || log.actionAtMs >= prev.actionAtMs) {
      _logs[log.instanceKey] = log;
    }
  }

  @override
  Future<void> upsertLogsBatch(List<DoseLog> logs) async {
    for (final l in logs) {
      await upsertLog(l);
    }
  }

  @override
  Future<DoseLog?> recordDoseWithStock({
    required DoseLog log,
    required double resolvedUnits,
    required bool adjustStock,
    required int nowMs,
  }) async {
    final prev = _logs[log.instanceKey];
    final monotonicTs = prev != null && log.actionAtMs <= prev.actionAtMs
        ? prev.actionAtMs + 1
        : log.actionAtMs;
    _logs[log.instanceKey] = DoseLog(
      id: prev?.id ?? log.id,
      medicineId: log.medicineId,
      scheduledDate: log.scheduledDate,
      scheduledTime: log.scheduledTime,
      status: log.status,
      actionAtMs: monotonicTs,
      snoozeUntilMs: log.snoozeUntilMs,
      unitsTaken: log.unitsTaken,
      source: log.source,
      clientActionId: log.clientActionId,
      revision: (prev?.revision ?? 0) + 1,
      note: log.note,
    );
    if (adjustStock) {
      final med = _medicines[log.medicineId];
      if (med?.stockOnHand != null) {
        final wasTaken = prev?.status == DoseLogStatus.taken;
        final isTaken = log.status == DoseLogStatus.taken;
        var delta = 0.0;
        if (!wasTaken && isTaken) {
          delta = -resolvedUnits;
        } else if (wasTaken && !isTaken) {
          delta = prev?.unitsTaken ?? resolvedUnits;
        }
        if (delta != 0.0) {
          final next = ((med!.stockOnHand! + delta) * 1000).round() / 1000.0;
          _medicines[med.id] = med.copyWith(
            stockOnHand: next < 0 ? 0.0 : next,
            updatedAtMs: nowMs,
          );
        }
      }
    }
    return prev;
  }

  @override
  Future<int> migrateSlotTimeHistory({
    required String medicineId,
    required Map<String, String> oldToNewTimeIso,
    DateKey? startDate,
    DateKey? endDate,
  }) async {
    var moved = 0;
    bool inRange(DateKey d) {
      if (startDate != null && d.isBefore(startDate)) return false;
      if (endDate != null && d.isAfter(endDate)) return false;
      return true;
    }

    for (final entry in oldToNewTimeIso.entries) {
      final oldTime = entry.key;
      final newTime = entry.value;
      if (oldTime == newTime) continue;
      final matchingLogs = _logs.values
          .where((l) =>
              l.medicineId == medicineId &&
              l.scheduledTime.iso == oldTime &&
              inRange(l.scheduledDate))
          .toList();
      for (final l in matchingLogs) {
        _logs.remove(l.instanceKey);
        final parts = newTime.split(':');
        final nt = TimeOfDayKey(int.parse(parts[0]), int.parse(parts[1]));
        final updated = DoseLog(
          id: l.id,
          medicineId: l.medicineId,
          scheduledDate: l.scheduledDate,
          scheduledTime: nt,
          status: l.status,
          actionAtMs: l.actionAtMs,
          snoozeUntilMs: l.snoozeUntilMs,
          unitsTaken: l.unitsTaken,
          source: l.source,
          clientActionId: l.clientActionId,
          revision: l.revision,
          note: l.note,
        );
        _logs[updated.instanceKey] = updated;
        moved++;
      }
      final matchingOvs = _overrides.values
          .where((o) =>
              o.medicineId == medicineId &&
              o.timeKey?.iso == oldTime &&
              inRange(o.overrideDate))
          .toList();
      for (final o in matchingOvs) {
        final parts = newTime.split(':');
        final nt = TimeOfDayKey(int.parse(parts[0]), int.parse(parts[1]));
        _overrides[o.id] = DayOverride(
          id: o.id,
          medicineId: o.medicineId,
          overrideDate: o.overrideDate,
          timeKey: nt,
          overrideType: o.overrideType,
          pairedOverrideId: o.pairedOverrideId,
          linkedDate: o.linkedDate,
          unitsAmount: o.unitsAmount,
          note: o.note,
          createdAtMs: o.createdAtMs,
        );
        moved++;
      }
    }
    return moved;
  }

  @override
  Future<bool> isNativeActionProcessed(String actionId) async =>
      _processedActions.containsKey(actionId);

  @override
  Future<void> markNativeActionsProcessed(
    List<String> actionIds,
    int processedAtMs,
  ) async {
    for (final id in actionIds) {
      _processedActions.putIfAbsent(id, () => processedAtMs);
    }
  }

  @override
  Future<void> pruneProcessedActionsOlderThan(int cutoffMs) async {
    _processedActions.removeWhere((_, ts) => ts < cutoffMs);
  }

  @override
  Future<AppSettings> getSettings() async => _settings;

  @override
  Future<void> saveSettings(AppSettings settings) async => _settings = settings;

  @override
  Future<void> replaceAllData({
    required List<Medicine> medicines,
    required List<DayOverride> overrides,
    required List<DoseLog> logs,
    required AppSettings settings,
  }) async {
    _medicines
      ..clear()
      ..addEntries(medicines.map((m) => MapEntry(m.id, m)));
    _overrides
      ..clear()
      ..addEntries(overrides.map((o) => MapEntry(o.id, o)));
    _logs
      ..clear()
      ..addEntries(logs.map((l) => MapEntry(l.instanceKey, l)));
    _settings = settings;
  }
}
