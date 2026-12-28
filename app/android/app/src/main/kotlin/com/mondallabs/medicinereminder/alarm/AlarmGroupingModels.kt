package com.mondallabs.medicinereminder.alarm

import com.mondallabs.medicinereminder.data.ActionLogModels
import org.json.JSONArray
import org.json.JSONObject

/**
 * Pure Kotlin (Android-free, JVM unit-testable) grouping logic for simultaneous
 * medicine alarms sharing the exact same `(dateIso, timeIso)`.
 */
object AlarmGroupingModels {
    const val DEFAULT_BURST_WINDOW_MS = 8_000L

    fun doseKey(medId: String, dateIso: String, timeIso: String): String =
        "$medId|$dateIso|$timeIso"

    fun parseItemsSafely(rawJson: String?): JSONArray {
        if (rawJson.isNullOrBlank()) return JSONArray()
        return try {
            JSONArray(rawJson)
        } catch (_: Throwable) {
            JSONArray()
        }
    }

    /**
     * Builds the deduplicated list of untaken, non-nag alarms scheduled at `(dateIso, timeIso)`.
     * Preserves `useFullScreenAlarm` / `isPersistentSticky` flags and always includes [fallbackItem]
     * if it is not already completed.
     */
    fun buildGroupForSlot(
        plannedAlarms: JSONArray,
        snapshot: JSONObject?,
        dateIso: String,
        timeIso: String,
        fallbackItem: JSONObject,
    ): JSONArray {
        val byKey = linkedMapOf<String, JSONObject>()

        fun consider(item: JSONObject) {
            val medId = item.optString("medicineId", "")
            val dIso = item.optString("dateIso", "")
            val tIso = item.optString("timeIso", "")
            if (medId.isEmpty() || dIso != dateIso || tIso != timeIso) return
            val role = item.optString("role", "primary")
            if (role == "nag") return
            if (ActionLogModels.isDoseCompleted(snapshot, medId, dIso, tIso)) return

            val key = doseKey(medId, dIso, tIso)
            val prev = byKey[key]
            if (prev == null) {
                byKey[key] = JSONObject(item.toString())
            } else {
                // Keep strongest alert/snooze attributes if duplicate trigger entries exist.
                if (item.optBoolean("useFullScreenAlarm", false)) {
                    prev.put("useFullScreenAlarm", true)
                }
                if (item.optBoolean("isPersistentSticky", false)) {
                    prev.put("isPersistentSticky", true)
                }
                val prevSnooze = prev.optInt("snoozeMinutes", 15).coerceIn(5, 120)
                val nextSnooze = item.optInt("snoozeMinutes", 15).coerceIn(5, 120)
                prev.put("snoozeMinutes", minOf(prevSnooze, nextSnooze))
                if (prev.optString("photoRelPath", "").isBlank() &&
                    item.optString("photoRelPath", "").isNotBlank()
                ) {
                    prev.put("photoRelPath", item.optString("photoRelPath"))
                }
            }
        }

        for (i in 0 until plannedAlarms.length()) {
            val obj = plannedAlarms.optJSONObject(i) ?: continue
            consider(obj)
        }
        consider(fallbackItem)

        val sorted = byKey.values.sortedWith(
            compareBy<JSONObject>(
                { it.optString("medicineName", "").lowercase() },
                { it.optString("medicineId", "") },
            ),
        )
        val out = JSONArray()
        for (obj in sorted) out.put(obj)
        return out
    }

    /** True if ANY medicine in [items] requires the full-screen alarm UI. */
    fun shouldLaunchGroupedFullScreen(items: JSONArray): Boolean {
        for (i in 0 until items.length()) {
            val obj = items.optJSONObject(i) ?: continue
            if (obj.optBoolean("useFullScreenAlarm", false)) return true
        }
        return false
    }

    /** True if ANY medicine in [items] requests a persistent sticky notification. */
    fun hasAnySticky(items: JSONArray): Boolean {
        for (i in 0 until items.length()) {
            val obj = items.optJSONObject(i) ?: continue
            if (obj.optBoolean("isPersistentSticky", false)) return true
        }
        return false
    }

    /** Shortest snooze duration (clamped 5..120 min) across all grouped items. */
    fun computeShortestSnoozeMinutes(items: JSONArray, fallback: Int = 15): Int {
        var best = Int.MAX_VALUE
        for (i in 0 until items.length()) {
            val obj = items.optJSONObject(i) ?: continue
            val m = obj.optInt("snoozeMinutes", fallback).coerceIn(5, 120)
            if (m < best) best = m
        }
        return if (best == Int.MAX_VALUE) fallback.coerceIn(5, 120) else best
    }

    /**
     * Appends untaken [incoming] items onto live [existing] items without duplicating `doseKey`.
     * Existing item order stays stable so mom never sees items jump around while reading.
     */
    fun mergeItems(
        existing: JSONArray,
        incoming: JSONArray,
        snapshot: JSONObject? = null,
    ): JSONArray {
        val merged = JSONArray()
        val seen = mutableSetOf<String>()

        fun addIfNew(obj: JSONObject) {
            val medId = obj.optString("medicineId", "")
            val dateIso = obj.optString("dateIso", "")
            val timeIso = obj.optString("timeIso", "")
            if (medId.isEmpty()) return
            if (snapshot != null && dateIso.isNotEmpty() && timeIso.isNotEmpty() &&
                ActionLogModels.isDoseCompleted(snapshot, medId, dateIso, timeIso)
            ) {
                return
            }
            val key = doseKey(medId, dateIso, timeIso)
            if (seen.add(key)) {
                merged.put(JSONObject(obj.toString()))
            }
        }

        for (i in 0 until existing.length()) {
            existing.optJSONObject(i)?.let(::addIfNew)
        }
        for (i in 0 until incoming.length()) {
            incoming.optJSONObject(i)?.let(::addIfNew)
        }
        return merged
    }

    fun isDuplicateBurst(
        lastKey: String?,
        lastMs: Long,
        newKey: String,
        nowMs: Long,
        windowMs: Long = DEFAULT_BURST_WINDOW_MS,
    ): Boolean {
        if (lastKey.isNullOrEmpty() || lastKey != newKey) return false
        return nowMs >= lastMs && (nowMs - lastMs) < windowMs
    }

    fun groupSummaryTitle(items: JSONArray, isBn: Boolean, strMap: JSONObject? = null): String {
        val count = items.length()
        if (count == 1) {
            val name = items.optJSONObject(0)?.optString("medicineName", "")?.takeIf { it.isNotBlank() }
                ?: if (isBn) "ওষুধ" else "Medicine"
            return if (isBn) "$name খাওয়ার সময় হয়েছে" else "Time for $name"
        }
        val fmt = strMap?.optString("groupTitleFmt", "")?.takeIf { it.isNotBlank() }
        return fmt?.replace("{n}", count.toString())
            ?: if (isBn) "${count}টি ওষুধ খাওয়ার সময় হয়েছে" else "Time for $count medicines"
    }

    fun groupSummaryBody(items: JSONArray): String {
        val names = mutableListOf<String>()
        for (i in 0 until items.length()) {
            val n = items.optJSONObject(i)?.optString("medicineName", "")?.trim().orEmpty()
            if (n.isNotEmpty()) names.add(n)
        }
        return names.joinToString(" • ")
    }

    fun itemToJson(
        notifId: Int,
        role: String,
        medId: String,
        medName: String,
        dosage: String,
        meal: String,
        dateIso: String,
        timeIso: String,
        snoozeMin: Int,
        fullScreen: Boolean,
        sticky: Boolean,
        photoRel: String,
    ): JSONObject = JSONObject()
        .put("id", notifId)
        .put("role", role)
        .put("medicineId", medId)
        .put("medicineName", medName)
        .put("dosageLabel", dosage)
        .put("mealLabel", meal)
        .put("dateIso", dateIso)
        .put("timeIso", timeIso)
        .put("snoozeMinutes", snoozeMin.coerceIn(5, 120))
        .put("useFullScreenAlarm", fullScreen)
        .put("isPersistentSticky", sticky)
        .put("photoRelPath", photoRel)
}
