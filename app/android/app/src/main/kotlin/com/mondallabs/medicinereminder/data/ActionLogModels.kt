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
        val dayCache = snapshot.optJSONObject("dayCache")
        val cachedDoses = dayCache?.optJSONObject(dateIso)?.optJSONArray("doses")
        val candidates = listOfNotNull(snapshot.optJSONArray("todayDoses"), cachedDoses)
        for (doses in candidates) {
            for (i in 0 until doses.length()) {
                val d = doses.optJSONObject(i) ?: continue
                if (d.optString("medicineId") == medicineId &&
                    d.optString("dateIso") == dateIso &&
                    d.optString("timeIso") == timeIso
                ) {
                    if (d.optBoolean("isTaken", false) || d.optBoolean("isSkipped", false)) {
                        return true
                    }
                }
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
        var anyModified = false

        val doses = snap.optJSONArray("todayDoses")
        if (doses != null) {
            val patched = patchDoseArray(doses, medicineId, dateIso, timeIso, status, timestampMs)
            if (patched != null) {
                anyModified = true
                snap.put("todayTaken", patched.taken)
                snap.put("todayPending", patched.pending)
                snap.put("todayTotal", patched.total)
                snap.put("todayStatus", patched.status)
                if (patched.nextPending != null) {
                    snap.put("nextDose", JSONObject(patched.nextPending.toString()))
                } else {
                    snap.put("nextDose", JSONObject.NULL)
                }

                val strip = snap.optJSONArray("weekStrip")
                if (strip != null) {
                    for (i in 0 until strip.length()) {
                        val cell = strip.optJSONObject(i) ?: continue
                        if (cell.optString("dateIso") == dateIso) {
                            cell.put("status", patched.status)
                            cell.put("taken", patched.taken)
                            cell.put("total", patched.total)
                        }
                    }
                }
            }
        }

        // Also patch the 30-day autonomous cache so closed-app actions persist across midnight.
        val dayCache = snap.optJSONObject("dayCache")
        val dayEntry = dayCache?.optJSONObject(dateIso)
        val cachedDoses = dayEntry?.optJSONArray("doses")
        if (dayEntry != null && cachedDoses != null) {
            val patchedDay = patchDoseArray(cachedDoses, medicineId, dateIso, timeIso, status, timestampMs)
            if (patchedDay != null) {
                anyModified = true
                dayEntry.put("taken", patchedDay.taken)
                dayEntry.put("pending", patchedDay.pending)
                dayEntry.put("total", patchedDay.total)
                dayEntry.put("status", patchedDay.status)
            }
        }

        return if (anyModified) snap.toString() else snap.toString()
    }

    private data class PatchedSummary(
        val taken: Int,
        val pending: Int,
        val total: Int,
        val status: String,
        val nextPending: JSONObject?,
    )

    private fun patchDoseArray(
        doses: JSONArray,
        medicineId: String,
        dateIso: String,
        timeIso: String,
        status: String,
        timestampMs: Long,
    ): PatchedSummary? {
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

        if (!modified) return null
        val total = doses.length()
        val newStatus = when {
            total == 0 -> "restDay"
            takenCount == total -> "allTaken"
            skippedCount == total -> "skipped"
            takenCount > 0 && takenCount + skippedCount == total -> "allTaken"
            takenCount > 0 -> "partial"
            else -> "takeToday"
        }
        return PatchedSummary(takenCount, pendingCount, total, newStatus, nextPending)
    }

    /**
     * Resolves the effective widget snapshot for [actualTodayIso] using the embedded 30-day
     * `dayCache` when the app has not been opened since midnight. Rebuilds `weekStrip` cleanly
     * with exact status tints and `dotColors` for the week containing [actualTodayIso].
     */
    fun resolveSnapshotForDate(rawSnapshot: String?, actualTodayIso: String): JSONObject? {
        val base = parseSnapshotSafely(rawSnapshot) ?: return null
        if (base.optString("todayIso", "") == actualTodayIso) return base

        val dayCache = base.optJSONObject("dayCache") ?: return base
        val targetDay = dayCache.optJSONObject(actualTodayIso) ?: return base

        val resolved = JSONObject(base.toString())
        val doses = targetDay.optJSONArray("doses") ?: JSONArray()
        var nextPending: JSONObject? = null
        for (i in 0 until doses.length()) {
            val d = doses.optJSONObject(i) ?: continue
            if (!d.optBoolean("isTaken", false) && !d.optBoolean("isSkipped", false)) {
                nextPending = d
                break
            }
        }

        resolved.put("todayIso", actualTodayIso)
        resolved.put("todayDisplay", targetDay.optString("display", base.optString("todayDisplay", "Today")))
        resolved.put("todayStatus", targetDay.optString("status", "restDay"))
        resolved.put("todayTotal", targetDay.optInt("total", doses.length()))
        resolved.put("todayTaken", targetDay.optInt("taken", 0))
        resolved.put("todayPending", targetDay.optInt("pending", 0))
        resolved.put("todayDoses", doses)
        if (nextPending != null) {
            resolved.put("nextDose", JSONObject(nextPending.toString()))
        } else {
            resolved.put("nextDose", JSONObject.NULL)
        }

        // Rebuild 7-day weekStrip around actualTodayIso honoring weekStartDay.
        val weekStartIso = computeWeekStartIso(actualTodayIso, base.optString("weekStartDay", "saturday"))
        if (weekStartIso != null) {
            val newStrip = JSONArray()
            for (offset in 0..6) {
                val iso = addDaysIso(weekStartIso, offset) ?: continue
                val cached = dayCache.optJSONObject(iso)
                if (cached != null) {
                    newStrip.put(
                        JSONObject()
                            .put("dateIso", iso)
                            .put("dayLabel", cached.optString("dayLabel", "-"))
                            .put("dayLabel3", cached.optString("dayLabel3", ""))
                            .put("dayNumber", cached.optInt("dayNumber", iso.substring(8, 10).toIntOrNull() ?: 0))
                            .put("status", cached.optString("status", "restDay"))
                            .put("isToday", iso == actualTodayIso)
                            .put("total", cached.optInt("total", 0))
                            .put("taken", cached.optInt("taken", 0))
                            .put("hasOverride", cached.optBoolean("hasOverride", false))
                            .put("dotColors", cached.optJSONArray("dotColors") ?: JSONArray()),
                    )
                }
            }
            if (newStrip.length() > 0) {
                resolved.put("weekStrip", newStrip)
            }
        }
        return resolved
    }

    private fun parseIsoToCalendar(iso: String): java.util.Calendar? {
        if (!Regex("^\\d{4}-\\d{2}-\\d{2}$").matches(iso)) return null
        val y = iso.substring(0, 4).toIntOrNull() ?: return null
        val m = iso.substring(5, 7).toIntOrNull() ?: return null
        val d = iso.substring(8, 10).toIntOrNull() ?: return null
        return java.util.Calendar.getInstance(java.util.Locale.US).apply {
            clear()
            set(y, m - 1, d, 12, 0, 0)
        }
    }

    private fun formatCalendarIso(cal: java.util.Calendar): String {
        val y = cal.get(java.util.Calendar.YEAR)
        val m = cal.get(java.util.Calendar.MONTH) + 1
        val d = cal.get(java.util.Calendar.DAY_OF_MONTH)
        return String.format(java.util.Locale.US, "%04d-%02d-%02d", y, m, d)
    }

    private fun addDaysIso(iso: String, days: Int): String? {
        val cal = parseIsoToCalendar(iso) ?: return null
        cal.add(java.util.Calendar.DAY_OF_MONTH, days)
        return formatCalendarIso(cal)
    }

    private fun computeWeekStartIso(iso: String, weekStartDay: String): String? {
        val cal = parseIsoToCalendar(iso) ?: return null
        val targetStart = when (weekStartDay.lowercase(java.util.Locale.US)) {
            "sunday" -> java.util.Calendar.SUNDAY
            "monday" -> java.util.Calendar.MONDAY
            else -> java.util.Calendar.SATURDAY
        }
        val currentDow = cal.get(java.util.Calendar.DAY_OF_WEEK)
        val delta = (currentDow - targetStart + 7) % 7
        cal.add(java.util.Calendar.DAY_OF_MONTH, -delta)
        return formatCalendarIso(cal)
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
