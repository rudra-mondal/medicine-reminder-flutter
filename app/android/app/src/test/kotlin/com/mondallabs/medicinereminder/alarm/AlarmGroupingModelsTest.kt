package com.mondallabs.medicinereminder.alarm

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AlarmGroupingModelsTest {

    private fun item(
        id: Int,
        medId: String,
        name: String,
        dateIso: String = "2026-12-28",
        timeIso: String = "09:00",
        role: String = "primary",
        snooze: Int = 15,
        fullScreen: Boolean = false,
        sticky: Boolean = false,
        photo: String = "",
    ): JSONObject = AlarmGroupingModels.itemToJson(
        notifId = id,
        role = role,
        medId = medId,
        medName = name,
        dosage = "1 tablet",
        meal = "After breakfast",
        dateIso = dateIso,
        timeIso = timeIso,
        snoozeMin = snooze,
        fullScreen = fullScreen,
        sticky = sticky,
        photoRel = photo,
    )

    @Test
    fun parseItemsSafely_handlesNullBlankAndCorruptJson() {
        assertEquals(0, AlarmGroupingModels.parseItemsSafely(null).length())
        assertEquals(0, AlarmGroupingModels.parseItemsSafely("").length())
        assertEquals(0, AlarmGroupingModels.parseItemsSafely("   ").length())
        assertEquals(0, AlarmGroupingModels.parseItemsSafely("{not-an-array").length())
        val valid = AlarmGroupingModels.parseItemsSafely(
            JSONArray().put(item(1, "m1", "Alpha")).toString(),
        )
        assertEquals(1, valid.length())
    }

    @Test
    fun buildGroupForSlot_mixesFullScreenAndStandard_excludesNagOtherTimesAndCompleted() {
        val planned = JSONArray()
            .put(item(11, "m-b", "Zyrtec", fullScreen = false, sticky = true, snooze = 20))
            .put(item(12, "m-a", "Amlodipine", fullScreen = true, sticky = false, snooze = 10))
            .put(item(13, "m-nag", "NagDose", role = "nag", fullScreen = true))
            .put(item(14, "m-later", "LaterPill", timeIso = "09:01", fullScreen = true))
            .put(item(15, "m-otherday", "TomorrowPill", dateIso = "2026-12-29", fullScreen = true))
            .put(item(16, "m-done", "AlreadyTaken", fullScreen = true))
            // Duplicate of m-a carrying a photo and shorter snooze
            .put(item(17, "m-a", "Amlodipine", fullScreen = false, sticky = true, snooze = 5, photo = "a.jpg"))

        val snapshot = JSONObject()
            .put("completedDoseKeys", JSONArray().put("m-done|2026-12-28|09:00"))

        val group = AlarmGroupingModels.buildGroupForSlot(
            plannedAlarms = planned,
            snapshot = snapshot,
            dateIso = "2026-12-28",
            timeIso = "09:00",
            fallbackItem = item(11, "m-b", "Zyrtec", fullScreen = false, sticky = true, snooze = 20),
        )

        assertEquals(2, group.length())
        // Sorted alphabetically: Amlodipine before Zyrtec
        val first = group.getJSONObject(0)
        val second = group.getJSONObject(1)
        assertEquals("m-a", first.getString("medicineId"))
        assertTrue(first.getBoolean("useFullScreenAlarm"))
        assertTrue(first.getBoolean("isPersistentSticky"))
        assertEquals(5, first.getInt("snoozeMinutes"))
        assertEquals("a.jpg", first.getString("photoRelPath"))
        assertEquals("m-b", second.getString("medicineId"))

        assertTrue(AlarmGroupingModels.shouldLaunchGroupedFullScreen(group))
        assertTrue(AlarmGroupingModels.hasAnySticky(group))
        assertEquals(5, AlarmGroupingModels.computeShortestSnoozeMinutes(group))
    }

    @Test
    fun buildGroupForSlot_returnsEmptyIfOnlyFallbackAndAlreadyCompleted() {
        val snapshot = JSONObject()
            .put("completedDoseKeys", JSONArray().put("m-done|2026-12-28|09:00"))
        val group = AlarmGroupingModels.buildGroupForSlot(
            plannedAlarms = JSONArray(),
            snapshot = snapshot,
            dateIso = "2026-12-28",
            timeIso = "09:00",
            fallbackItem = item(1, "m-done", "Done"),
        )
        assertEquals(0, group.length())
        assertFalse(AlarmGroupingModels.shouldLaunchGroupedFullScreen(group))
        assertFalse(AlarmGroupingModels.hasAnySticky(group))
        assertEquals(15, AlarmGroupingModels.computeShortestSnoozeMinutes(group))
    }

    @Test
    fun computeShortestSnoozeMinutes_clampsToRangeAndUsesFallbackWhenEmpty() {
        val arr = JSONArray()
            .put(item(1, "m1", "A", snooze = 1)) // clamped to 5
            .put(item(2, "m2", "B", snooze = 30))
        assertEquals(5, AlarmGroupingModels.computeShortestSnoozeMinutes(arr))

        val high = JSONArray().put(item(1, "m1", "A", snooze = 500)) // clamped to 120
        assertEquals(120, AlarmGroupingModels.computeShortestSnoozeMinutes(high))
        assertEquals(20, AlarmGroupingModels.computeShortestSnoozeMinutes(JSONArray(), fallback = 20))
    }

    @Test
    fun mergeItems_preservesOrderDeduplicatesAndDropsCompleted() {
        val existing = JSONArray()
            .put(item(1, "m-z", "Zyrtec", timeIso = "09:00"))
            .put(item(2, "m-done", "Finished", timeIso = "09:00"))
        val incoming = JSONArray()
            .put(item(1, "m-z", "Zyrtec", timeIso = "09:00")) // duplicate
            .put(item(3, "m-a", "Aspirin", timeIso = "09:01"))
        val snapshot = JSONObject()
            .put("completedDoseKeys", JSONArray().put("m-done|2026-12-28|09:00"))

        val merged = AlarmGroupingModels.mergeItems(existing, incoming, snapshot)
        assertEquals(2, merged.length())
        assertEquals("m-z", merged.getJSONObject(0).getString("medicineId"))
        assertEquals("m-a", merged.getJSONObject(1).getString("medicineId"))
    }

    @Test
    fun isDuplicateBurst_respectsKeyAndWindowBoundaries() {
        assertFalse(AlarmGroupingModels.isDuplicateBurst(null, 1000L, "2026-12-28|09:00", 1500L))
        assertFalse(AlarmGroupingModels.isDuplicateBurst("2026-12-28|08:00", 1000L, "2026-12-28|09:00", 1500L))
        assertTrue(AlarmGroupingModels.isDuplicateBurst("2026-12-28|09:00", 1000L, "2026-12-28|09:00", 8999L))
        assertFalse(AlarmGroupingModels.isDuplicateBurst("2026-12-28|09:00", 1000L, "2026-12-28|09:00", 9000L))
        assertFalse(AlarmGroupingModels.isDuplicateBurst("2026-12-28|09:00", 5000L, "2026-12-28|09:00", 4000L))
    }

    @Test
    fun groupSummaryTitleAndBody_formatSingleMultiAndLocalizedStrings() {
        val single = JSONArray().put(item(1, "m1", "Napa"))
        assertEquals("Time for Napa", AlarmGroupingModels.groupSummaryTitle(single, isBn = false))
        assertEquals("Napa খাওয়ার সময় হয়েছে", AlarmGroupingModels.groupSummaryTitle(single, isBn = true))

        val multi = JSONArray()
            .put(item(1, "m1", "Napa"))
            .put(item(2, "m2", "Vitamin D"))
        assertEquals("Time for 2 medicines", AlarmGroupingModels.groupSummaryTitle(multi, isBn = false))
        assertEquals("2টি ওষুধ খাওয়ার সময় হয়েছে", AlarmGroupingModels.groupSummaryTitle(multi, isBn = true))
        val custom = JSONObject().put("groupTitleFmt", "একসাথে {n}টি ওষুধ নিন")
        assertEquals("একসাথে 2টি ওষুধ নিন", AlarmGroupingModels.groupSummaryTitle(multi, isBn = true, strMap = custom))
        assertEquals("Napa • Vitamin D", AlarmGroupingModels.groupSummaryBody(multi))
    }
}
