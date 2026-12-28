package com.mondallabs.medicinereminder.data

import com.mondallabs.medicinereminder.alarm.AlarmScheduler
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

    @Test
    fun resolveSnapshotForDate_rollsAcrossMidnightAndWeekBoundaryUsingDayCache() {
        val daySat = JSONObject()
            .put("dateIso", "2026-12-26")
            .put("display", "Sat, 26 Dec")
            .put("dayLabel", "Sa")
            .put("dayLabel3", "Sat")
            .put("dayNumber", 26)
            .put("status", "takeToday")
            .put("total", 1)
            .put("taken", 0)
            .put("pending", 1)
            .put("hasOverride", false)
            .put("dotColors", JSONArray().put(0xFFF06E53L))
            .put(
                "doses",
                JSONArray().put(
                    JSONObject()
                        .put("medicineId", "med-future")
                        .put("medicineName", "Night Cap")
                        .put("dateIso", "2026-12-26")
                        .put("timeIso", "23:00")
                        .put("timeLabel", "11:00 PM")
                        .put("isTaken", false)
                        .put("isSkipped", false),
                ),
            )
        val daySun = JSONObject()
            .put("dateIso", "2026-12-27")
            .put("display", "Sun, 27 Dec")
            .put("dayLabel", "Su")
            .put("dayLabel3", "Sun")
            .put("dayNumber", 27)
            .put("status", "restDay")
            .put("total", 0)
            .put("taken", 0)
            .put("pending", 0)
            .put("hasOverride", false)
            .put("dotColors", JSONArray())
            .put("doses", JSONArray())

        val base = JSONObject(sampleSnapshot(todayIso = "2026-12-25"))
            .put("weekStartDay", "saturday")
            .put(
                "dayCache",
                JSONObject()
                    .put("2026-12-26", daySat)
                    .put("2026-12-27", daySun),
            )

        val resolved = ActionLogModels.resolveSnapshotForDate(base.toString(), "2026-12-26")!!
        assertFalse(ActionLogModels.needsDayRollover(resolved.toString(), "2026-12-26"))
        assertEquals("2026-12-26", resolved.getString("todayIso"))
        assertEquals("Sat, 26 Dec", resolved.getString("todayDisplay"))
        assertEquals("Night Cap", resolved.getJSONObject("nextDose").getString("medicineName"))
        val strip = resolved.getJSONArray("weekStrip")
        assertEquals(7, strip.length())
        assertTrue(strip.getJSONObject(0).getBoolean("isToday"))
        assertEquals(0xFFF06E53L.toInt(), strip.getJSONObject(0).getJSONArray("dotColors").getLong(0).toInt())
        assertEquals(27, strip.getJSONObject(1).getInt("dayNumber"))
        assertEquals("restDay", strip.getJSONObject(6).getString("status"))

        // Closed-app widget tap on Day 2 persists into dayCache and blocks future nag alerts.
        val patched = ActionLogModels.patchSnapshotForAction(
            rawSnapshot = base.toString(),
            medicineId = "med-future",
            dateIso = "2026-12-26",
            timeIso = "23:00",
            status = "taken",
            timestampMs = 9999L,
        )
        val afterTap = ActionLogModels.resolveSnapshotForDate(patched, "2026-12-26")!!
        assertEquals("allTaken", afterTap.getString("todayStatus"))
        assertTrue(ActionLogModels.isDoseCompleted(JSONObject(patched!!), "med-future", "2026-12-26", "23:00"))

        // Past the 30-day cache falls back gracefully to needsDayRollover == true.
        val expired = ActionLogModels.resolveSnapshotForDate(base.toString(), "2027-03-01")!!
        assertTrue(ActionLogModels.needsDayRollover(expired.toString(), "2027-03-01"))
    }

    @Test
    fun forDoseId_matchesDartNotificationIdAllocatorExactly() {
        // Golden IDs emitted by Dart NotificationIdAllocator.forDose in audit_regression_test.dart.
        val snoozeId = AlarmScheduler.forDoseId("vitamine", "2026-12-28", "09:00", "snooze", 0)
        val primaryId = AlarmScheduler.forDoseId("vitamine", "2026-12-28", "09:00", "primary", 0)
        assertEquals(1182776112, snoozeId)
        assertEquals(1375530187, primaryId)
    }

    @Test
    fun completedDoseKeys_andOriginalTotalWorkBeyond8Doses() {
        val doses = JSONArray()
        for (i in 0 until 8) {
            doses.put(
                JSONObject()
                    .put("medicineId", "m$i")
                    .put("dateIso", "2026-12-28")
                    .put("timeIso", String.format("%02d:00", 7 + i))
                    .put("isTaken", false)
                    .put("isSkipped", false),
            )
        }
        val base = JSONObject()
            .put("todayIso", "2026-12-28")
            .put("todayStatus", "takeToday")
            .put("todayTotal", 10)
            .put("todayTaken", 0)
            .put("todayPending", 10)
            .put("todayDoses", doses)
            .put("completedDoseKeys", JSONArray().put("m9|2026-12-28|16:00"))
            .toString()

        assertTrue(ActionLogModels.isDoseCompleted(JSONObject(base), "m9", "2026-12-28", "16:00"))

        val patched = ActionLogModels.patchSnapshotForAction(
            rawSnapshot = base,
            medicineId = "m0",
            dateIso = "2026-12-28",
            timeIso = "07:00",
            status = "taken",
            timestampMs = 1000L,
        )
        val obj = JSONObject(patched!!)
        assertEquals(10, obj.getInt("todayTotal"))
        assertEquals(1, obj.getInt("todayTaken"))
        assertEquals(9, obj.getInt("todayPending"))
        assertEquals("partial", obj.getString("todayStatus"))
    }

    @Test
    fun resolveSnapshotForDate_advancesOverdueWithoutOpeningApp() {
        val base = JSONObject(sampleSnapshot(todayIso = "2026-12-28"))
            .put("overdueGraceMinutes", 60)
            .toString()
        val beforeOverdue = ActionLogModels.resolveSnapshotForDate(base, "2026-12-28", 9 * 60 + 30)!!
        assertEquals("takeToday", beforeOverdue.getString("todayStatus"))
        val afterOverdue = ActionLogModels.resolveSnapshotForDate(base, "2026-12-28", 10 * 60 + 5)!!
        assertEquals("overdue", afterOverdue.getString("todayStatus"))
    }

    @Test
    fun appendPendingAction_capsAt200Entries() {
        var raw = "[]"
        for (i in 1..205) {
            raw = ActionLogModels.appendPendingAction(
                raw, "act-$i", "m1", "2026-12-28", "09:00", "taken", i.toLong(), null, "widget",
            )
        }
        val arr = JSONArray(raw)
        assertEquals(200, arr.length())
        assertEquals("act-6", arr.getJSONObject(0).getString("actionId"))
        assertEquals("act-205", arr.getJSONObject(199).getString("actionId"))
    }
}
