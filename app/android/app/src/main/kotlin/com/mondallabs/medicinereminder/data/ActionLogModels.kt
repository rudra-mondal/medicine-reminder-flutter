package com.mondallabs.medicinereminder.data

import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale

/**
 * Pure Kotlin (Android-free, JVM unit-testable) snapshot patching & 30-day rollover helpers.
 * Guarantees idempotency, safe corruption fallback, and zero crashes on malformed JSON.
 */
object ActionLogModels {
    private const val MAX_PENDING_ACTIONS = 200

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

    private fun doseKey(medId: String, dateIso: String, timeIso: String): String =
        "$medId|$dateIso|$timeIso"

    /**
     * Checks whether `(medicineId, dateIso, timeIso)` is already marked `taken` or `skipped`
     * in `completedDoseKeys`, `todayDoses`, or `dayCache[dateIso].doses` (works even past 8 doses/day).
     */
    fun isDoseCompleted(
        snapshot: JSONObject?,
        medicineId: String,
        dateIso: String,
        timeIso: String,
    ): Boolean {
        if (snapshot == null) return false
        val targetKey = doseKey(medicineId, dateIso, timeIso)
        val completed = snapshot.optJSONArray("completedDoseKeys")
        if (completed != null) {
            for (i in 0 until completed.length()) {
                if (completed.optString(i) == targetKey) return true
            }
        }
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
     * Appends a pending native action idempotently by `actionId`, bounded at [MAX_PENDING_ACTIONS].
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
                return arr.toString()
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
        // Bound SharedPreferences growth if app stays closed for months.
        if (arr.length() <= MAX_PENDING_ACTIONS) return arr.toString()
        val trimmed = JSONArray()
        for (i in (arr.length() - MAX_PENDING_ACTIONS) until arr.length()) {
            trimmed.put(arr.get(i))
        }
        return trimmed.toString()
    }

    /**
     * Optimistically patches `widget_snapshot.json` when a user taps Taken / Snooze / Skip
     * on a widget or notification so all 4 widgets redraw instantaneously (<10 ms).
     * Preserves original `total` when days have >8 doses and keeps `completedDoseKeys` synced.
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

        // Keep compact completedDoseKeys updated even for doses #9+ outside truncated arrays.
        val key = doseKey(medicineId, dateIso, timeIso)
        val completedArr = snap.optJSONArray("completedDoseKeys") ?: JSONArray()
        val nextCompleted = JSONArray()
        var foundCompleted = false
        for (i in 0 until completedArr.length()) {
            val existing = completedArr.optString(i)
            if (existing == key) {
                foundCompleted = true
                if (status == "taken" || status == "skipped") {
                    nextCompleted.put(existing)
                } else {
                    anyModified = true
                }
            } else if (existing.isNotEmpty()) {
                nextCompleted.put(existing)
            }
        }
        if ((status == "taken" || status == "skipped") && !foundCompleted) {
            nextCompleted.put(key)
            anyModified = true
        }
        snap.put("completedDoseKeys", nextCompleted)

        val doses = snap.optJSONArray("todayDoses")
        val origTodayTotal = snap.optInt("todayTotal", doses?.length() ?: 0)
        if (doses != null) {
            val patched = patchDoseArray(
                doses = doses,
                medicineId = medicineId,
                dateIso = dateIso,
                timeIso = timeIso,
                status = status,
                timestampMs = timestampMs,
                originalTotal = origTodayTotal,
            )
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
            val origDayTotal = dayEntry.optInt("total", cachedDoses.length())
            val patchedDay = patchDoseArray(
                doses = cachedDoses,
                medicineId = medicineId,
                dateIso = dateIso,
                timeIso = timeIso,
                status = status,
                timestampMs = timestampMs,
                originalTotal = origDayTotal,
            )
            if (patchedDay != null) {
                anyModified = true
                dayEntry.put("taken", patchedDay.taken)
                dayEntry.put("pending", patchedDay.pending)
                dayEntry.put("total", patchedDay.total)
                dayEntry.put("status", patchedDay.status)
            }
        }

        return if (anyModified) snap.toString() else rawSnapshot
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
        originalTotal: Int,
    ): PatchedSummary? {
        var modified = false
        var takenCount = 0
        var skippedCount = 0
        var pendingInSlice = 0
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
                    pendingInSlice++
                    if (nextPending == null) nextPending = d
                }
            }
        }

        if (!modified) return null
        val total = maxOf(originalTotal, doses.length())
        val extraBeyondSlice = maxOf(0, total - doses.length())
        val pending = pendingInSlice + extraBeyondSlice
        val newStatus = when {
            total == 0 -> "restDay"
            takenCount == total -> "allTaken"
            skippedCount == total -> "skipped"
            takenCount > 0 && takenCount + skippedCount == total -> "allTaken"
            takenCount > 0 -> "partial"
            else -> "takeToday"
        }
        return PatchedSummary(takenCount, pending, total, newStatus, nextPending)
    }

    /**
     * Resolves the effective widget snapshot for [actualTodayIso] using the embedded 30-day
     * `dayCache` when the app has not been opened since midnight. Rebuilds a full 7-day `weekStrip`
     * with exact status tints, `dotColors`, and placeholders near the end of the cache.
     * Optionally computes closed-app `overdue`/`missed` statuses against [nowMinutesOfDay].
     */
    fun resolveSnapshotForDate(
        rawSnapshot: String?,
        actualTodayIso: String,
        nowMinutesOfDay: Int? = null,
    ): JSONObject? {
        val base = parseSnapshotSafely(rawSnapshot) ?: return null
        val cachedToday = base.optString("todayIso", "")
        val resolved: JSONObject
        if (cachedToday == actualTodayIso) {
            resolved = JSONObject(base.toString())
        } else {
            val dayCache = base.optJSONObject("dayCache") ?: return base
            val targetDay = dayCache.optJSONObject(actualTodayIso) ?: return base

            resolved = JSONObject(base.toString())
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
        }

        // Advance closed-app overdue/missed statuses cleanly against wall clock.
        val grace = resolved.optInt("overdueGraceMinutes", 60)
        val todayDoses = resolved.optJSONArray("todayDoses")
        val curStatus = resolved.optString("todayStatus", "restDay")
        if (nowMinutesOfDay != null && todayDoses != null &&
            (curStatus == "takeToday" || curStatus == "upcomingTake" || curStatus == "partial")
        ) {
            var hasOverdue = false
            for (i in 0 until todayDoses.length()) {
                val d = todayDoses.optJSONObject(i) ?: continue
                if (d.optBoolean("isTaken", false) || d.optBoolean("isSkipped", false)) continue
                if (!d.optBoolean("reminderEnabled", true)) continue
                val tMin = parseTimeMinutes(d.optString("timeIso", "")) ?: continue
                if (nowMinutesOfDay >= tMin + grace) {
                    hasOverdue = true
                    break
                }
            }
            if (hasOverdue) resolved.put("todayStatus", "overdue")
        }

        // Rebuild full 7-day weekStrip around actualTodayIso honoring weekStartDay.
        val dayCache = resolved.optJSONObject("dayCache")
        val weekStartIso = computeWeekStartIso(actualTodayIso, resolved.optString("weekStartDay", "saturday"))
        if (dayCache != null && weekStartIso != null && cachedToday != actualTodayIso) {
            val newStrip = JSONArray()
            for (offset in 0..6) {
                val iso = addDaysIso(weekStartIso, offset) ?: continue
                val cached = dayCache.optJSONObject(iso)
                val dayNum = cached?.optInt("dayNumber", -1)?.takeIf { it > 0 }
                    ?: (iso.substring(8, 10).toIntOrNull() ?: 0)
                val rawCellStatus = cached?.optString("status", "restDay") ?: "restDay"
                val cellStatus = if (iso < actualTodayIso &&
                    (rawCellStatus == "takeToday" || rawCellStatus == "upcomingTake" ||
                        rawCellStatus == "partial" || rawCellStatus == "overdue")
                ) {
                    "missed"
                } else {
                    rawCellStatus
                }
                newStrip.put(
                    JSONObject()
                        .put("dateIso", iso)
                        .put("dayLabel", cached?.optString("dayLabel", "-") ?: "-")
                        .put("dayLabel3", cached?.optString("dayLabel3", "") ?: "")
                        .put("dayNumber", dayNum)
                        .put("status", cellStatus)
                        .put("isToday", iso == actualTodayIso)
                        .put("total", cached?.optInt("total", 0) ?: 0)
                        .put("taken", cached?.optInt("taken", 0) ?: 0)
                        .put("hasOverride", cached?.optBoolean("hasOverride", false) ?: false)
                        .put("dotColors", cached?.optJSONArray("dotColors") ?: JSONArray()),
                )
            }
            resolved.put("weekStrip", newStrip)
        }
        return resolved
    }

    private fun parseTimeMinutes(timeIso: String): Int? {
        val parts = timeIso.split(":")
        if (parts.size != 2) return null
        val h = parts[0].toIntOrNull() ?: return null
        val m = parts[1].toIntOrNull() ?: return null
        return if (h in 0..23 && m in 0..59) h * 60 + m else null
    }

    private fun parseIsoToCalendar(iso: String): Calendar? {
        if (!Regex("^\\d{4}-\\d{2}-\\d{2}$").matches(iso)) return null
        val y = iso.substring(0, 4).toIntOrNull() ?: return null
        val m = iso.substring(5, 7).toIntOrNull() ?: return null
        val d = iso.substring(8, 10).toIntOrNull() ?: return null
        return Calendar.getInstance(Locale.US).apply {
            clear()
            set(y, m - 1, d, 12, 0, 0)
        }
    }

    private fun formatCalendarIso(cal: Calendar): String {
        val y = cal.get(Calendar.YEAR)
        val m = cal.get(Calendar.MONTH) + 1
        val d = cal.get(Calendar.DAY_OF_MONTH)
        return String.format(Locale.US, "%04d-%02d-%02d", y, m, d)
    }

    private fun addDaysIso(iso: String, days: Int): String? {
        val cal = parseIsoToCalendar(iso) ?: return null
        cal.add(Calendar.DAY_OF_MONTH, days)
        return formatCalendarIso(cal)
    }

    private fun computeWeekStartIso(iso: String, weekStartDay: String): String? {
        val cal = parseIsoToCalendar(iso) ?: return null
        val targetStart = when (weekStartDay.lowercase(Locale.US)) {
            "sunday" -> Calendar.SUNDAY
            "monday" -> Calendar.MONDAY
            else -> Calendar.SATURDAY
        }
        val currentDow = cal.get(Calendar.DAY_OF_WEEK)
        val delta = (currentDow - targetStart + 7) % 7
        cal.add(Calendar.DAY_OF_MONTH, -delta)
        return formatCalendarIso(cal)
    }

    fun needsDayRollover(rawSnapshot: String?, actualTodayIso: String): Boolean {
        val snap = parseSnapshotSafely(rawSnapshot) ?: return false
        val cachedToday = snap.optString("todayIso", "")
        return cachedToday.isNotEmpty() && cachedToday != actualTodayIso
    }

    fun needsDayRollover(snapshot: JSONObject?, actualTodayIso: String): Boolean {
        if (snapshot == null) return false
        val cachedToday = snapshot.optString("todayIso", "")
        return cachedToday.isNotEmpty() && cachedToday != actualTodayIso
    }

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
