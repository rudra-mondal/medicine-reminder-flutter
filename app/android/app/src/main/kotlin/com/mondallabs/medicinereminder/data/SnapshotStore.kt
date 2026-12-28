package com.mondallabs.medicinereminder.data

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/**
 * Synchronized SharedPreferences store bridging Flutter and native Kotlin receivers.
 * Uses synchronous `commit()` on critical writes to survive immediate process termination on 2 GB RAM.
 */
object SnapshotStore {
    const val PREFS_NAME = "HomeWidgetPreferences"
    const val KEY_SNAPSHOT_JSON = "mr_widget_snapshot_json"
    const val KEY_PENDING_ACTIONS = "mr_pending_actions_json"
    const val KEY_PLANNED_ALARMS = "mr_planned_alarms_json"
    const val KEY_MIDNIGHT_AT_MS = "mr_midnight_rollover_ms"
    const val KEY_ACTIVE_NOTIF_IDS = "mr_active_notif_ids_json"
    const val KEY_LAST_BOOT_RESCHEDULE_MS = "mr_last_boot_reschedule_ms"
    const val KEY_LAST_GROUP_FIRE_KEY = "mr_last_group_fire_key"
    const val KEY_LAST_GROUP_FIRE_MS = "mr_last_group_fire_ms"

    private val lock = Any()

    /**
     * Atomically claims a grouped alarm slot `(dateIso|timeIso)` for a short burst window so
     * simultaneous broadcasts for 2–3 medicines trigger ONE sound & ONE alarm screen.
     */
    fun tryClaimGroupFire(
        context: Context,
        groupKey: String,
        nowMs: Long = System.currentTimeMillis(),
        windowMs: Long = 8_000L,
    ): Boolean = synchronized(lock) {
        val p = prefs(context)
        val lastKey = p.getString(KEY_LAST_GROUP_FIRE_KEY, null)
        val lastMs = p.getLong(KEY_LAST_GROUP_FIRE_MS, 0L)
        if (lastKey == groupKey && nowMs >= lastMs && (nowMs - lastMs) < windowMs) {
            return@synchronized false
        }
        p.edit()
            .putString(KEY_LAST_GROUP_FIRE_KEY, groupKey)
            .putLong(KEY_LAST_GROUP_FIRE_MS, nowMs)
            .commit()
        true
    }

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

    fun clearPendingActions(context: Context) = synchronized(lock) {
        prefs(context).edit().putString(KEY_PENDING_ACTIONS, "[]").commit()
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

    fun upsertActiveAlarm(context: Context, alarmObj: JSONObject) = synchronized(lock) {
        val p = prefs(context)
        val id = alarmObj.optInt("id", -1)
        if (id <= 0) return@synchronized
        val alarms = ActionLogModels.parseArraySafely(p.getString(KEY_PLANNED_ALARMS, "[]"))
        val nextAlarms = JSONArray()
        for (i in 0 until alarms.length()) {
            val item = alarms.optJSONObject(i) ?: continue
            if (item.optInt("id", -1) != id) nextAlarms.put(item)
        }
        nextAlarms.put(alarmObj)

        val ids = ActionLogModels.parseArraySafely(p.getString(KEY_ACTIVE_NOTIF_IDS, "[]"))
        var seen = false
        for (i in 0 until ids.length()) {
            if (ids.optInt(i, -1) == id) seen = true
        }
        if (!seen) ids.put(id)

        p.edit()
            .putString(KEY_PLANNED_ALARMS, nextAlarms.toString())
            .putString(KEY_ACTIVE_NOTIF_IDS, ids.toString())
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

    fun removeActiveNotifIds(context: Context, remove: Set<Int>) = synchronized(lock) {
        if (remove.isEmpty()) return@synchronized
        val p = prefs(context)
        val ids = ActionLogModels.parseArraySafely(p.getString(KEY_ACTIVE_NOTIF_IDS, "[]"))
        val remaining = JSONArray()
        for (i in 0 until ids.length()) {
            val v = ids.optInt(i, -1)
            if (v > 0 && !remove.contains(v)) remaining.put(v)
        }
        p.edit().putString(KEY_ACTIVE_NOTIF_IDS, remaining.toString()).commit()
    }

    fun readActiveNotifIds(context: Context): JSONArray = synchronized(lock) {
        ActionLogModels.parseArraySafely(prefs(context).getString(KEY_ACTIVE_NOTIF_IDS, "[]"))
    }

    /** Returns `true` if at least [windowMs] passed since last boot/quickboot reschedule. */
    fun shouldRunBootReschedule(context: Context, nowMs: Long, windowMs: Long = 5_000L): Boolean =
        synchronized(lock) {
            val p = prefs(context)
            val last = p.getLong(KEY_LAST_BOOT_RESCHEDULE_MS, 0L)
            if (nowMs - last in 0 until windowMs) return@synchronized false
            p.edit().putLong(KEY_LAST_BOOT_RESCHEDULE_MS, nowMs).commit()
            true
        }
}
