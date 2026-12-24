package com.mondallabs.medicinereminder.data

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/**
 * Synchronized SharedPreferences store bridging Flutter `home_widget` and native Kotlin receivers.
 * Uses synchronous `commit()` on critical writes to survive immediate process termination on 2 GB RAM.
 */
object SnapshotStore {
    const val PREFS_NAME = "HomeWidgetPreferences"
    const val KEY_SNAPSHOT_JSON = "mr_widget_snapshot_json"
    const val KEY_PENDING_ACTIONS = "mr_pending_actions_json"
    const val KEY_PLANNED_ALARMS = "mr_planned_alarms_json"
    const val KEY_MIDNIGHT_AT_MS = "mr_midnight_rollover_ms"
    const val KEY_ACTIVE_NOTIF_IDS = "mr_active_notif_ids_json"

    private val lock = Any()

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun readSnapshotRaw(context: Context): String? = synchronized(lock) {
        prefs(context).getString(KEY_SNAPSHOT_JSON, null)
    }

    fun readSnapshot(context: Context): JSONObject? =
        ActionLogModels.parseSnapshotSafely(readSnapshotRaw(context))

    fun writeSnapshotRaw(context: Context, rawJson: String) = synchronized(lock) {
        prefs(context).edit().putString(KEY_SNAPSHOT_JSON, rawJson).commit()
    }

    fun readPendingActionsRaw(context: Context): String = synchronized(lock) {
        prefs(context).getString(KEY_PENDING_ACTIONS, "[]") ?: "[]"
    }

    fun recordActionAndPatchSnapshot(
        context: Context,
        actionId: String,
        medicineId: String,
        dateIso: String,
        timeIso: String,
        status: String,
        timestampMs: Long,
        snoozeUntilMs: Long?,
        source: String,
    ) = synchronized(lock) {
        val p = prefs(context)
        val currentPending = p.getString(KEY_PENDING_ACTIONS, "[]")
        val nextPending = ActionLogModels.appendPendingAction(
            existingRaw = currentPending,
            actionId = actionId,
            medicineId = medicineId,
            dateIso = dateIso,
            timeIso = timeIso,
            status = status,
            timestampMs = timestampMs,
            snoozeUntilMs = snoozeUntilMs,
            source = source,
        )
        val currentSnap = p.getString(KEY_SNAPSHOT_JSON, null)
        val patchedSnap = ActionLogModels.patchSnapshotForAction(
            rawSnapshot = currentSnap,
            medicineId = medicineId,
            dateIso = dateIso,
            timeIso = timeIso,
            status = status,
            timestampMs = timestampMs,
        )
        val editor = p.edit().putString(KEY_PENDING_ACTIONS, nextPending)
        if (patchedSnap != null) {
            editor.putString(KEY_SNAPSHOT_JSON, patchedSnap)
        }
        editor.commit()
    }

    fun ackPendingActions(context: Context, ackIds: Set<String>) = synchronized(lock) {
        val p = prefs(context)
        val current = p.getString(KEY_PENDING_ACTIONS, "[]")
        val remaining = ActionLogModels.removeAcknowledgedActions(current, ackIds)
        p.edit().putString(KEY_PENDING_ACTIONS, remaining).commit()
    }

    fun savePlannedAlarms(context: Context, alarmsJson: String, midnightAtMs: Long) =
        synchronized(lock) {
            prefs(context).edit()
                .putString(KEY_PLANNED_ALARMS, alarmsJson)
                .putLong(KEY_MIDNIGHT_AT_MS, midnightAtMs)
                .commit()
        }

    fun readPlannedAlarms(context: Context): JSONArray = synchronized(lock) {
        ActionLogModels.parseArraySafely(prefs(context).getString(KEY_PLANNED_ALARMS, "[]"))
    }

    fun readMidnightAtMs(context: Context): Long = synchronized(lock) {
        prefs(context).getLong(KEY_MIDNIGHT_AT_MS, 0L)
    }

    fun saveActiveNotifIds(context: Context, idsJson: String) = synchronized(lock) {
        prefs(context).edit().putString(KEY_ACTIVE_NOTIF_IDS, idsJson).commit()
    }

    fun readActiveNotifIds(context: Context): JSONArray = synchronized(lock) {
        ActionLogModels.parseArraySafely(prefs(context).getString(KEY_ACTIVE_NOTIF_IDS, "[]"))
    }
}
