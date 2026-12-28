import '../../core/ids/id_generator.dart';
import '../models/dose_log.dart';
import '../models/medicine.dart';
import '../models/pending_action.dart';
import 'schedule_engine.dart';

class ReconciliationResult {
  const ReconciliationResult({
    required this.logsToUpsert,
    required this.processedActionIds,
    required this.ignoredCount,
  });

  final List<DoseLog> logsToUpsert;
  final List<String> processedActionIds;
  final int ignoredCount;
}

/// Idempotently reconciles queued native Kotlin actions against existing SQLite logs.
///
/// Rules:
/// - Duplicate `actionId` already present in [alreadyProcessedIds] -> skipped.
/// - Unknown / soft-deleted medicine -> quarantined/acknowledged safely.
/// - Future corrupt timestamp (`> nowMs + 24h`) -> quarantined safely.
/// - Timestamp precedence: an older queued native action NEVER overwrites a newer app action
///   (e.g., stale native `taken` from 08:05 will not overwrite a user `undo` from 08:10).
abstract final class ActionReconciler {
  static ReconciliationResult reconcile({
    required List<PendingNativeAction> pendingActions,
    required Set<String> alreadyProcessedIds,
    required Map<String, Medicine> medicinesById,
    required Map<String, DoseLog> existingLogsByInstanceKey,
    required int nowMs,
  }) {
    final maxAllowedFutureMs = nowMs + const Duration(hours: 24).inMilliseconds;
    final seenInBatch = <String>{};
    final workingLogs = Map<String, DoseLog>.of(existingLogsByInstanceKey);
    final upserts = <String, DoseLog>{};
    final processedIds = <String>[];
    var ignored = 0;

    // Process chronologically so later actions win cleanly.
    final sorted = List<PendingNativeAction>.of(pendingActions)
      ..sort((a, b) => a.timestampMs.compareTo(b.timestampMs));

    for (final action in sorted) {
      if (alreadyProcessedIds.contains(action.actionId) ||
          !seenInBatch.add(action.actionId)) {
        ignored++;
        continue;
      }

      // Always acknowledge processed/quarantined IDs so bad entries don't loop forever.
      processedIds.add(action.actionId);

      final med = medicinesById[action.medicineId];
      if (med == null || action.timestampMs > maxAllowedFutureMs) {
        ignored++;
        continue;
      }

      final instanceKey =
          '${action.medicineId}|${action.scheduledDate.iso}|${action.scheduledTime.iso}';
      final current = workingLogs[instanceKey];

      if (current != null && action.timestampMs < current.actionAtMs) {
        ignored++;
        continue;
      }

      // Never let a stale/equal snooze downgrade a confirmed `taken`.
      if (current != null &&
          current.status == DoseLogStatus.taken &&
          action.status == DoseLogStatus.snoozed &&
          action.timestampMs <= current.actionAtMs) {
        ignored++;
        continue;
      }

      double? resolvedUnits;
      if (action.status == DoseLogStatus.taken) {
        final slots = ScheduleEngine.slotsForDate(med, action.scheduledDate);
        final match = slots
            .where((s) => s.time == action.scheduledTime)
            .firstOrNull;
        resolvedUnits = match?.units ??
            (med.unitsPerDose > 0 ? med.unitsPerDose : 1.0);
      }

      final updated = current != null
          ? current.copyWith(
              status: action.status,
              actionAtMs: action.timestampMs,
              snoozeUntilMs:
                  action.status == DoseLogStatus.snoozed ? action.snoozeUntilMs : null,
              clearSnooze: action.status != DoseLogStatus.snoozed,
              unitsTaken: resolvedUnits ?? current.unitsTaken,
              source: action.source,
              clientActionId: action.actionId,
              revision: current.revision + 1,
            )
          : DoseLog(
              id: IdGenerator.uuidV4(),
              medicineId: action.medicineId,
              scheduledDate: action.scheduledDate,
              scheduledTime: action.scheduledTime,
              status: action.status,
              actionAtMs: action.timestampMs,
              snoozeUntilMs:
                  action.status == DoseLogStatus.snoozed ? action.snoozeUntilMs : null,
              unitsTaken: resolvedUnits,
              source: action.source,
              clientActionId: action.actionId,
              revision: 1,
            );

      workingLogs[instanceKey] = updated;
      upserts[instanceKey] = updated;
    }

    return ReconciliationResult(
      logsToUpsert: upserts.values.toList(),
      processedActionIds: processedIds,
      ignoredCount: ignored,
    );
  }
}
