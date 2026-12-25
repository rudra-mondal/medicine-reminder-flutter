package com.mondallabs.medicinereminder.data

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ActionLogModelsTest {

    private fun sampleSnapshot(
        todayIso: String = "2026-12-25",
        twoDoses: Boolean = false,
    ): String {
        val doses = JSONArray().put(
            JSONObject()
                .put("medicineId", "med-1")
                .put("medicineName", "Morning Pill")
                .put("dateIso", todayIso)
                .put("timeIso", "09:00")
                .put("timeLabel", "9:00 AM")
                .put("isTaken", false)
                .put("isSkipped", false),
        )
        if (twoDoses) {
            doses.put(
                JSONObject()
                    .put("medicineId", "med-2")
                    .put("medicineName", "Evening Pill")
                    .put("dateIso", todayIso)
                    .put("timeIso", "21:00")
                    .put("timeLabel", "9:00 PM")
                    .put("isTaken", false)
                    .put("isSkipped", false),
            )
        }
        val strip = JSONArray().put(
            JSONObject()
                .put("dateIso", todayIso)
                .put("isToday", true)
                .put("status", "takeToday")
                .put("taken", 0)
                .put("total", doses.length()),
        )
        return JSONObject()
            .put("todayIso", todayIso)
            .put("todayStatus", "takeToday")
            .put("todayTotal", doses.length())
            .put("todayTaken", 0)
            .put("todayPending", doses.length())
            .put("todayDoses", doses)
            .put("weekStrip", strip)
            .toString()
    }

    @Test
    fun parseSnapshotSafely_rejectsCorruptJson() {
        assertNull(ActionLogModels.parseSnapshotSafely(null))
        assertNull(ActionLogModels.parseSnapshotSafely(""))
        assertNull(ActionLogModels.parseSnapshotSafely("{broken"))
        assertNull(ActionLogModels.parseSnapshotSafely("{}"))
        assertNotNull(ActionLogModels.parseSnapshotSafely(sampleSnapshot()))
    }

    @Test
    fun appendPendingAction_isIdempotentByActionId() {
        val once = ActionLogModels.appendPendingAction(
            existingRaw = "[]",
            actionId = "act-1",
            medicineId = "med-1",
            dateIso = "2026-12-25",
            timeIso = "09:00",
            status = "taken",
            timestampMs = 1000L,
            snoozeUntilMs = null,
            source = "widget",
        )
        val twice = ActionLogModels.appendPendingAction(
            existingRaw = once,
            actionId = "act-1",
            medicineId = "med-1",
            dateIso = "2026-12-25",
            timeIso = "09:00",
            status = "taken",
            timestampMs = 2000L,
            snoozeUntilMs = null,
            source = "widget",
        )
        assertEquals(1, JSONArray(twice).length())
    }

    @Test
    fun patchSnapshotForAction_singleDoseFlipsToAllTaken() {
        val patched = ActionLogModels.patchSnapshotForAction(
            rawSnapshot = sampleSnapshot(),
            medicineId = "med-1",
            dateIso = "2026-12-25",
            timeIso = "09:00",
            status = "taken",
            timestampMs = 5000L,
        )
        val obj = JSONObject(patched!!)
        assertEquals("allTaken", obj.getString("todayStatus"))
        assertEquals(1, obj.getInt("todayTaken"))
        assertEquals(0, obj.getInt("todayPending"))
        assertTrue(obj.isNull("nextDose"))
        assertEquals("allTaken", obj.getJSONArray("weekStrip").getJSONObject(0).getString("status"))
        assertTrue(ActionLogModels.isDoseCompleted(obj, "med-1", "2026-12-25", "09:00"))
    }

    @Test
    fun patchSnapshotForAction_twoDosesFirstTakenBecomesPartial() {
        val patched = ActionLogModels.patchSnapshotForAction(
            rawSnapshot = sampleSnapshot(twoDoses = true),
            medicineId = "med-1",
            dateIso = "2026-12-25",
            timeIso = "09:00",
            status = "taken",
            timestampMs = 5000L,
        )
        val obj = JSONObject(patched!!)
        assertEquals("partial", obj.getString("todayStatus"))
        assertEquals(1, obj.getInt("todayTaken"))
        assertEquals(1, obj.getInt("todayPending"))
        assertEquals("med-2", obj.getJSONObject("nextDose").getString("medicineId"))
        assertFalse(ActionLogModels.isDoseCompleted(obj, "med-2", "2026-12-25", "21:00"))
    }

    @Test
    fun needsDayRollover_detectsMidnightBoundary() {
        assertFalse(ActionLogModels.needsDayRollover(sampleSnapshot("2026-12-25"), "2026-12-25"))
        assertTrue(ActionLogModels.needsDayRollover(sampleSnapshot("2026-12-25"), "2026-12-26"))
        assertFalse(ActionLogModels.needsDayRollover("not-json", "2026-12-26"))
    }

    @Test
    fun removeAcknowledgedActions_keepsUnacknowledgedOnly() {
        val raw = ActionLogModels.appendPendingAction(
            existingRaw = ActionLogModels.appendPendingAction(
                "[]", "a1", "m1", "2026-12-25", "09:00", "taken", 10L, null, "widget",
            ),
            actionId = "a2",
            medicineId = "m2",
            dateIso = "2026-12-25",
            timeIso = "21:00",
            status = "snoozed",
            timestampMs = 20L,
            snoozeUntilMs = 999L,
            source = "notification",
        )
        val rem = JSONArray(ActionLogModels.removeAcknowledgedActions(raw, setOf("a1")))
        assertEquals(1, rem.length())
        assertEquals("a2", rem.getJSONObject(0).getString("actionId"))
    }

    @Test
    fun patchSnapshotForAction_preservesLocaleAndStringsMap() {
        val snapObj = JSONObject(sampleSnapshot())
            .put("localeCode", "bn")
            .put(
                "strings",
                JSONObject()
                    .put("takeToday", "আজ ওষুধ আছে")
                    .put("markTaken", "খেয়েছি ✓"),
            )
        val patched = ActionLogModels.patchSnapshotForAction(
            rawSnapshot = snapObj.toString(),
            medicineId = "med-1",
            dateIso = "2026-12-25",
            timeIso = "09:00",
            status = "taken",
            timestampMs = 5000L,
        )
        val out = JSONObject(patched!!)
        assertEquals("bn", out.getString("localeCode"))
        assertEquals("খেয়েছি ✓", out.getJSONObject("strings").getString("markTaken"))
        assertEquals("allTaken", out.getString("todayStatus"))
    }
}
