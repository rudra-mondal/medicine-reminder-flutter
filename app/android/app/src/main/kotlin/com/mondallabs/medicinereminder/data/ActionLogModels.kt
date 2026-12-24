package com.mondallabs.medicinereminder.data

import org.json.JSONArray
import org.json.JSONObject

/**
 * Pure Kotlin (Android-free, JVM unit-testable) snapshot patching & action queue helpers.
 * Guarantees idempotency, safe corruption fallback, and zero crashes on malformed JSON.
 */
object ActionLogModels {

    fun parseSnapshotSafely(rawJson: String?): JSONObject? {
        if (rawJson.isNullOrBlank()) return null
        return try {
            val obj = JSONObject(rawJson)
            if (obj.has("todayStatus")) obj else null
        } catch (_: Throwable) {
            null
        }
    }

    fun parseArraySafely(rawJson: String?): JSONArray {
        if (rawJson.isNullOrBlank()) return JSONArray()
        return try {
            JSONArray(rawJson)
        } catch (_: Throwable) {
            JSONArray()
        }
    }

    /**
     * Checks whether a given `(medicineId, dateIso, timeIso)` dose is already marked
     * `taken` or `skipped` in the current snapshot.
     */
    fun isDoseCompleted(
        snapshot: JSONObject?,
        medicineId: String,
        dateIso: String,
        timeIso: String,
    ): Boolean {
        if (snapshot == null) return false
        val doses = snapshot.optJSONArray("todayDoses") ?: return false
        for (i in 0 until doses.length()) {
            val d = doses.optJSONObject(i) ?: continue
            if (d.optString("medicineId") == medicineId &&
                d.optString("dateIso") == dateIso &&
                d.optString("timeIso") == timeIso
            ) {
                return d.optBoolean("isTaken", false) || d.optBoolean("isSkipped", false)
            }
        }
        return false
    }

    /**
     * Appends a pending native action idempotently by `actionId`.
     */
    fun appendPendingAction(
        existingRaw: String?,
        actionId: String,
        medicineId: String,
        dateIso: String,
        timeIso: String,
        status: String,
        timestampMs: Long,
        snoozeUntilMs: Long?,
        source: String,
    ): String {
        val arr = parseArraySafely(existingRaw)
        for (i in 0 until arr.length()) {
            val item = arr.optJSONObject(i) ?: continue
            if (item.optString("actionId") == actionId) {
                return arr.toString() // strictly idempotent
            }
        }
        val obj = JSONObject()
            .put("actionId", actionId)
            .put("medicineId", medicineId)
            .put("scheduledDate", dateIso)
            .put("scheduledTime", timeIso)
            .put("status", status)
            .put("timestampMs", timestampMs)
            .put("source", source)
        if (snoozeUntilMs != null) {
            obj.put("snoozeUntilMs", snoozeUntilMs)
        }
        arr.put(obj)
        return arr.toString()
    }

    /**
     * Optimistically patches `widget_snapshot.json` when Mom taps Taken / Snooze / Skip
     * on a widget or notification so all 4 widgets redraw instantaneously (<10 ms).
     */
    fun patchSnapshotForAction(
        rawSnapshot: String?,
        medicineId: String,
        dateIso: String,
        timeIso: String,
        status: String,
        timestampMs: Long,
    ): String? {
        val snap = parseSnapshotSafely(rawSnapshot) ?: return rawSnapshot
        val doses = snap.optJSONArray("todayDoses") ?: return snap.toString()

        var modified = false
        var takenCount = 0
        var skippedCount = 0
        var pendingCount = 0
        var nextPending: JSONObject? = null

        for (i in 0 until doses.length()) {
            val d = doses.optJSONObject(i) ?: continue
            if (d.optString("medicineId") == medicineId &&
                d.optString("dateIso") == dateIso &&
                d.optString("timeIso") == timeIso
            ) {
                modified = true
                when (status) {
                    "taken" -> {
                        d.put("state", "taken")
                        d.put("isTaken", true)
                        d.put("isSkipped", false)
                        d.put("takenAtMs", timestampMs)
                    }
                    "skipped" -> {
                        d.put("state", "skipped")
                        d.put("isTaken", false)
                        d.put("isSkipped", true)
                    }
                    "snoozed" -> {
                        d.put("state", "snoozed")
                        d.put("isTaken", false)
                        d.put("isSkipped", false)
                    }
                    "undone" -> {
                        d.put("state", "due")
                        d.put("isTaken", false)
                        d.put("isSkipped", false)
                        d.remove("takenAtMs")
                    }
                }
            }
            val isTaken = d.optBoolean("isTaken", false)
            val isSkipped = d.optBoolean("isSkipped", false)
            when {
                isTaken -> takenCount++
                isSkipped -> skippedCount++
                else -> {
                    pendingCount++
                    if (nextPending == null) nextPending = d
                }
            }
        }

        if (!modified) return snap.toString()

        val total = doses.length()
        val newTodayStatus = when {
            total == 0 -> snap.optString("todayStatus", "restDay")
            takenCount == total -> "allTaken"
            skippedCount == total -> "skipped"
            takenCount > 0 && takenCount + skippedCount == total -> "allTaken"
            takenCount > 0 -> "partial"
            else -> "takeToday"
        }

        snap.put("todayTaken", takenCount)
        snap.put("todayPending", pendingCount)
        snap.put("todayTotal", total)
        snap.put("todayStatus", newTodayStatus)
        if (nextPending != null) {
            snap.put("nextDose", JSONObject(nextPending.toString()))
        } else {
            snap.put("nextDose", JSONObject.NULL)
        }

        // Update today cell inside weekStrip so Weekly Strip widget flips instantly too.
        val strip = snap.optJSONArray("weekStrip")
        if (strip != null) {
            for (i in 0 until strip.length()) {
                val cell = strip.optJSONObject(i) ?: continue
                if (cell.optBoolean("isToday", false) || cell.optString("dateIso") == dateIso) {
                    cell.put("status", newTodayStatus)
                    cell.put("taken", takenCount)
                    cell.put("total", total)
                }
            }
        }
        return snap.toString()
    }

    /**
     * Rolls the cached snapshot forward if a midnight alarm fires before Flutter opens.
     * Safe fallback: if cached `todayIso` != `actualTodayIso`, marks banner so UI refreshes cleanly.
     */
    fun needsDayRollover(rawSnapshot: String?, actualTodayIso: String): Boolean {
        val snap = parseSnapshotSafely(rawSnapshot) ?: return false
        val cachedToday = snap.optString("todayIso", "")
        return cachedToday.isNotEmpty() && cachedToday != actualTodayIso
    }

    /**
     * Removes acknowledged action IDs from the pending queue.
     */
    fun removeAcknowledgedActions(existingRaw: String?, ackIds: Set<String>): String {
        if (ackIds.isEmpty()) return parseArraySafely(existingRaw).toString()
        val arr = parseArraySafely(existingRaw)
        val remaining = JSONArray()
        for (i in 0 until arr.length()) {
            val item = arr.optJSONObject(i) ?: continue
            if (!ackIds.contains(item.optString("actionId"))) {
                remaining.put(item)
            }
        }
        return remaining.toString()
    }
}
