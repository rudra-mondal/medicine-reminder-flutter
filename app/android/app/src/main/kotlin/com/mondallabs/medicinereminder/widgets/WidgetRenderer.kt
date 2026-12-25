package com.mondallabs.medicinereminder.widgets

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.view.View
import android.widget.RemoteViews
import com.mondallabs.medicinereminder.MainActivity
import com.mondallabs.medicinereminder.R
import com.mondallabs.medicinereminder.alarm.AlarmScheduler
import com.mondallabs.medicinereminder.alarm.MedicineActionReceiver
import com.mondallabs.medicinereminder.data.ActionLogModels
import com.mondallabs.medicinereminder.data.SnapshotStore
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

object WidgetRenderer {

    private val isoFormat = SimpleDateFormat("yyyy-MM-dd", Locale.US)

    private fun s(snap: JSONObject?, key: String, fallback: String): String {
        val map = snap?.optJSONObject("strings") ?: return fallback
        val v = map.optString(key, "")
        return if (v.isNotBlank()) v else fallback
    }

    fun refreshAll(context: Context) {
        val mgr = AppWidgetManager.getInstance(context)
        val rawSnap = SnapshotStore.readSnapshotRaw(context)
        val actualTodayIso = isoFormat.format(Date())
        val snap = ActionLogModels.resolveSnapshotForDate(rawSnap, actualTodayIso)
        val staleDay = snap == null ||
            ActionLogModels.needsDayRollover(snap.toString(), actualTodayIso)

        updateBadgeWidgets(context, mgr, snap, staleDay)
        updateTodayStatusWidgets(context, mgr, snap, staleDay)
        updateTodayScheduleWidgets(context, mgr, snap, staleDay)
        updateWeeklyStripWidgets(context, mgr, snap, staleDay)
    }

    private fun openAppIntent(context: Context, requestCode: Int, tab: String = "today"): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra("open_tab", tab)
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun markTakenIntent(
        context: Context,
        requestCode: Int,
        dose: JSONObject,
    ): PendingIntent {
        val intent = Intent(context, MedicineActionReceiver::class.java).apply {
            action = AlarmScheduler.ACTION_MARK_TAKEN
            putExtra(AlarmScheduler.EXTRA_MED_ID, dose.optString("medicineId"))
            putExtra(AlarmScheduler.EXTRA_DATE_ISO, dose.optString("dateIso"))
            putExtra(AlarmScheduler.EXTRA_TIME_ISO, dose.optString("timeIso"))
            putExtra(AlarmScheduler.EXTRA_SOURCE, "widget")
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun badgeStyle(snap: JSONObject?, status: String): Triple<Int, String, String> = when (status) {
        "allTaken" -> Triple(R.drawable.widget_bg_emerald, s(snap, "badgeDone", "DONE"), "#07724E")
        "restDay" -> Triple(R.drawable.widget_bg_slate, s(snap, "badgeRest", "REST"), "#52657A")
        "paused" -> Triple(R.drawable.widget_bg_slate, s(snap, "badgePause", "PAUSE"), "#52657A")
        "overdue", "missed" -> Triple(R.drawable.widget_bg_amber, s(snap, "badgeDue", "DUE!"), "#9A5B02")
        "partial", "takeToday", "upcomingTake" ->
            Triple(R.drawable.widget_bg_teal, s(snap, "badgeTake", "TAKE"), "#0F213B")
        "skipped" -> Triple(R.drawable.widget_bg_slate, s(snap, "badgeSkip", "SKIP"), "#52657A")
        else -> Triple(R.drawable.widget_bg_card, s(snap, "badgeOpen", "OPEN"), "#1F3F6B")
    }

    private fun updateBadgeWidgets(
        context: Context,
        mgr: AppWidgetManager,
        snap: JSONObject?,
        staleDay: Boolean,
    ) {
        val ids = mgr.getAppWidgetIds(ComponentName(context, StatusBadgeWidgetProvider::class.java))
        if (ids.isEmpty()) return

        val status = if (staleDay) "empty" else (snap?.optString("todayStatus", "empty") ?: "empty")
        val pending = snap?.optInt("todayPending", 0) ?: 0
        val (bgRes, shortLabel, colorHex) = badgeStyle(snap, status)

        val glyph = when (status) {
            "allTaken" -> "✓"
            "restDay" -> "—"
            "paused" -> "II"
            "overdue", "missed" -> "!"
            "takeToday", "partial", "upcomingTake" -> if (pending > 0) "$pending" else "•"
            "skipped" -> "↷"
            else -> "+"
        }

        for (id in ids) {
            val rv = RemoteViews(context.packageName, R.layout.widget_status_badge)
            rv.setInt(R.id.badge_root, "setBackgroundResource", bgRes)
            rv.setTextViewText(R.id.badge_glyph, glyph)
            rv.setTextColor(R.id.badge_glyph, Color.parseColor(colorHex))
            rv.setTextViewText(R.id.badge_label, if (staleDay) s(snap, "badgeOpen", "TAP") else shortLabel)
            rv.setTextColor(R.id.badge_label, Color.parseColor(colorHex))
            rv.setOnClickPendingIntent(R.id.badge_root, openAppIntent(context, 4000 + id, "today"))
            mgr.updateAppWidget(id, rv)
        }
    }

    private fun updateTodayStatusWidgets(
        context: Context,
        mgr: AppWidgetManager,
        snap: JSONObject?,
        staleDay: Boolean,
    ) {
        val ids = mgr.getAppWidgetIds(ComponentName(context, TodayStatusWidgetProvider::class.java))
        if (ids.isEmpty()) return

        val status = if (staleDay) "empty" else (snap?.optString("todayStatus", "empty") ?: "empty")
        val dateLabel = snap?.optString("todayDisplay", "Today") ?: "Today"
        val nextDose = snap?.optJSONObject("nextDose")
        val taken = snap?.optInt("todayTaken", 0) ?: 0
        val total = snap?.optInt("todayTotal", 0) ?: 0

        val (bgRes, headline, headlineColor) = when {
            staleDay -> Triple(R.drawable.widget_bg_card, s(snap, "newDay", "NEW DAY"), "#1F3F6B")
            status == "allTaken" -> Triple(R.drawable.widget_bg_emerald, s(snap, "allDone", "ALL DONE ✓"), "#07724E")
            status == "restDay" -> Triple(R.drawable.widget_bg_slate, s(snap, "restDay", "REST DAY"), "#52657A")
            status == "paused" -> Triple(R.drawable.widget_bg_slate, s(snap, "paused", "PAUSED"), "#52657A")
            status == "overdue" || status == "missed" ->
                Triple(R.drawable.widget_bg_amber, s(snap, "doseDue", "DOSE DUE"), "#9A5B02")
            status == "skipped" -> Triple(R.drawable.widget_bg_slate, s(snap, "skipped", "SKIPPED"), "#52657A")
            status == "takeToday" || status == "partial" ->
                Triple(R.drawable.widget_bg_teal, s(snap, "takeToday", "TAKE TODAY"), "#0F213B")
            else -> Triple(R.drawable.widget_bg_card, s(snap, "setUp", "SET UP"), "#1F3F6B")
        }

        for (id in ids) {
            val rv = RemoteViews(context.packageName, R.layout.widget_today_status)
            rv.setInt(R.id.ts_root, "setBackgroundResource", bgRes)
            rv.setTextViewText(R.id.ts_date, dateLabel)
            rv.setTextViewText(R.id.ts_headline, headline)
            rv.setTextColor(R.id.ts_headline, Color.parseColor(headlineColor))
            rv.setOnClickPendingIntent(R.id.ts_root, openAppIntent(context, 4200 + id, "today"))

            if (!staleDay && nextDose != null) {
                val medName = nextDose.optString("medicineName", "Medicine")
                val timeLabel = nextDose.optString("timeLabel", "")
                val dosage = nextDose.optString("dosageLabel", "")
                val meal = nextDose.optString("mealLabel", "")
                val meta = listOf(dosage, meal).filter { it.isNotBlank() }.joinToString(" • ")

                rv.setViewVisibility(R.id.ts_med_name, View.VISIBLE)
                rv.setTextViewText(R.id.ts_med_name, medName)

                rv.setViewVisibility(R.id.ts_med_time, if (timeLabel.isNotBlank()) View.VISIBLE else View.GONE)
                rv.setTextViewText(R.id.ts_med_time, timeLabel)

                rv.setViewVisibility(R.id.ts_med_meta, if (meta.isNotBlank()) View.VISIBLE else View.GONE)
                rv.setTextViewText(R.id.ts_med_meta, meta)

                rv.setViewVisibility(R.id.ts_btn_taken, View.VISIBLE)
                rv.setTextViewText(R.id.ts_btn_taken_label, s(snap, "markTaken", "MARK TAKEN"))
                rv.setOnClickPendingIntent(
                    R.id.ts_btn_taken,
                    markTakenIntent(context, 4300 + id, nextDose),
                )
            } else {
                rv.setViewVisibility(R.id.ts_med_name, View.GONE)
                rv.setViewVisibility(R.id.ts_med_time, View.GONE)
                rv.setViewVisibility(R.id.ts_med_meta, View.VISIBLE)
                rv.setTextViewText(
                    R.id.ts_med_meta,
                    when {
                        staleDay -> s(snap, "tapRefresh", "Tap to refresh today's schedule")
                        status == "allTaken" -> "${s(snap, "allDoneSubtitle", "All doses completed today")} ($taken/$total)"
                        status == "restDay" -> s(snap, "noMedicineToday", "No medicine scheduled today")
                        status == "paused" -> s(snap, "paused", "All medicines paused")
                        else -> s(snap, "emptySchedule", "Tap to add your first medicine")
                    },
                )
                rv.setViewVisibility(R.id.ts_btn_taken, View.GONE)
            }
            mgr.updateAppWidget(id, rv)
        }
    }

    private fun updateTodayScheduleWidgets(
        context: Context,
        mgr: AppWidgetManager,
        snap: JSONObject?,
        staleDay: Boolean,
    ) {
        val ids = mgr.getAppWidgetIds(ComponentName(context, TodayTomorrowWidgetProvider::class.java))
        if (ids.isEmpty()) return

        val rowIds = intArrayOf(R.id.tt_row_1, R.id.tt_row_2, R.id.tt_row_3, R.id.tt_row_4)
        val checkIds = intArrayOf(R.id.tt_check_1, R.id.tt_check_2, R.id.tt_check_3, R.id.tt_check_4)
        val nameIds = intArrayOf(R.id.tt_name_1, R.id.tt_name_2, R.id.tt_name_3, R.id.tt_name_4)
        val metaIds = intArrayOf(R.id.tt_meta_1, R.id.tt_meta_2, R.id.tt_meta_3, R.id.tt_meta_4)
        val timeIds = intArrayOf(R.id.tt_time_1, R.id.tt_time_2, R.id.tt_time_3, R.id.tt_time_4)

        val dateLabel = snap?.optString("todayDisplay", "Today") ?: "Today"
        val status = if (staleDay) "empty" else (snap?.optString("todayStatus", "empty") ?: "empty")
        val doses = if (staleDay) null else snap?.optJSONArray("todayDoses")
        val total = snap?.optInt("todayTotal", 0) ?: 0
        val taken = snap?.optInt("todayTaken", 0) ?: 0
        val pending = snap?.optInt("todayPending", 0) ?: 0

        val headerBadge = when {
            staleDay -> s(snap, "newDay", "NEW DAY")
            status == "allTaken" -> s(snap, "allDone", "ALL DONE")
            status == "restDay" -> s(snap, "restDay", "REST DAY")
            status == "overdue" || status == "missed" -> s(snap, "doseDue", "DUE NOW")
            status == "takeToday" || status == "partial" -> s(snap, "takeToday", "TAKE TODAY")
            status == "paused" -> s(snap, "paused", "PAUSED")
            else -> s(snap, "badgeOpen", "OPEN")
        }

        for (id in ids) {
            val rv = RemoteViews(context.packageName, R.layout.widget_today_tomorrow)
            rv.setTextViewText(R.id.tt_header_title, dateLabel)
            rv.setTextViewText(R.id.tt_header_badge, headerBadge)
            rv.setOnClickPendingIntent(R.id.tt_root, openAppIntent(context, 4400 + id, "today"))

            val count = doses?.length() ?: 0
            if (count == 0) {
                rv.setViewVisibility(R.id.tt_empty_msg, View.VISIBLE)
                rv.setTextViewText(
                    R.id.tt_empty_msg,
                    when {
                        staleDay -> s(snap, "tapRefresh", "Tap to refresh today's schedule")
                        status == "restDay" -> s(snap, "restDayRow", "REST DAY — No medicine today")
                        status == "paused" -> s(snap, "paused", "Schedules are paused")
                        else -> s(snap, "emptySchedule", "Tap to add your first medicine")
                    },
                )
                for (r in 0..3) rv.setViewVisibility(rowIds[r], View.GONE)
                rv.setViewVisibility(R.id.tt_footer, View.GONE)
            } else {
                rv.setViewVisibility(R.id.tt_empty_msg, View.GONE)
                for (r in 0..3) {
                    val d = if (r < count) doses?.optJSONObject(r) else null
                    if (d == null) {
                        rv.setViewVisibility(rowIds[r], View.GONE)
                        continue
                    }
                    rv.setViewVisibility(rowIds[r], View.VISIBLE)
                    val isTaken = d.optBoolean("isTaken", false)
                    val isSkipped = d.optBoolean("isSkipped", false)
                    val reminderOn = d.optBoolean("reminderEnabled", true)
                    val belaLabel = d.optString("belaLabel", "")
                    val dosage = d.optString("dosageLabel", "")
                    val meal = d.optString("mealLabel", "")
                    val metaParts = buildList {
                        if (reminderOn && belaLabel.isNotBlank()) add(belaLabel)
                        if (dosage.isNotBlank()) add(dosage)
                        if (meal.isNotBlank()) add(meal)
                    }
                    val metaText = metaParts.joinToString(" • ")

                    rv.setTextViewText(nameIds[r], d.optString("medicineName", "Medicine"))
                    rv.setTextViewText(metaIds[r], metaText)
                    rv.setViewVisibility(metaIds[r], if (metaText.isNotBlank()) View.VISIBLE else View.GONE)
                    rv.setTextViewText(timeIds[r], d.optString("timeLabel", ""))
                    rv.setImageViewResource(
                        checkIds[r],
                        when {
                            isTaken -> R.drawable.widget_check_done
                            isSkipped -> R.drawable.widget_check_skipped
                            else -> R.drawable.widget_check_pending
                        },
                    )
                    rv.setTextColor(
                        nameIds[r],
                        Color.parseColor(if (isTaken) "#64748B" else "#0F213B"),
                    )
                    rv.setTextColor(
                        metaIds[r],
                        Color.parseColor(if (isTaken) "#94A3B8" else "#52657A"),
                    )
                    if (!isTaken && !isSkipped) {
                        rv.setOnClickPendingIntent(
                            rowIds[r],
                            markTakenIntent(context, 4500 + id * 10 + r, d),
                        )
                    } else {
                        rv.setOnClickPendingIntent(
                            rowIds[r],
                            openAppIntent(context, 4500 + id * 10 + r, "today"),
                        )
                    }
                }
                val footerText = when {
                    count > 4 -> s(snap, "moreDosesFmt", "+{n} more in app")
                        .replace("{n}", (count - 4).toString())
                    status == "allTaken" -> "${s(snap, "allDoneSubtitle", "All doses completed")} ($taken/$total)"
                    pending > 0 -> "$taken/$total • ${s(snap, "tapToMarkHint", "Tap a dose to mark taken")}"
                    else -> ""
                }
                rv.setViewVisibility(R.id.tt_footer, if (footerText.isNotBlank()) View.VISIBLE else View.GONE)
                rv.setTextViewText(R.id.tt_footer, footerText)
            }
            mgr.updateAppWidget(id, rv)
        }
    }

    private fun updateWeeklyStripWidgets(
        context: Context,
        mgr: AppWidgetManager,
        snap: JSONObject?,
        staleDay: Boolean,
    ) {
        val ids = mgr.getAppWidgetIds(ComponentName(context, WeeklyStripWidgetProvider::class.java))
        if (ids.isEmpty()) return

        val boxIds = intArrayOf(
            R.id.ws_box_0, R.id.ws_box_1, R.id.ws_box_2, R.id.ws_box_3,
            R.id.ws_box_4, R.id.ws_box_5, R.id.ws_box_6,
        )
        val lblIds = intArrayOf(
            R.id.ws_lbl_0, R.id.ws_lbl_1, R.id.ws_lbl_2, R.id.ws_lbl_3,
            R.id.ws_lbl_4, R.id.ws_lbl_5, R.id.ws_lbl_6,
        )
        val numIds = intArrayOf(
            R.id.ws_num_0, R.id.ws_num_1, R.id.ws_num_2, R.id.ws_num_3,
            R.id.ws_num_4, R.id.ws_num_5, R.id.ws_num_6,
        )
        val chkIds = intArrayOf(
            R.id.ws_chk_0, R.id.ws_chk_1, R.id.ws_chk_2, R.id.ws_chk_3,
            R.id.ws_chk_4, R.id.ws_chk_5, R.id.ws_chk_6,
        )
        val ovrIds = intArrayOf(
            R.id.ws_ovr_0, R.id.ws_ovr_1, R.id.ws_ovr_2, R.id.ws_ovr_3,
            R.id.ws_ovr_4, R.id.ws_ovr_5, R.id.ws_ovr_6,
        )
        val moreIds = intArrayOf(
            R.id.ws_more_0, R.id.ws_more_1, R.id.ws_more_2, R.id.ws_more_3,
            R.id.ws_more_4, R.id.ws_more_5, R.id.ws_more_6,
        )
        val emptyIds = intArrayOf(
            R.id.ws_empty_0, R.id.ws_empty_1, R.id.ws_empty_2, R.id.ws_empty_3,
            R.id.ws_empty_4, R.id.ws_empty_5, R.id.ws_empty_6,
        )
        val dotMatrix = arrayOf(
            intArrayOf(R.id.ws_d0_0, R.id.ws_d0_1, R.id.ws_d0_2, R.id.ws_d0_3),
            intArrayOf(R.id.ws_d1_0, R.id.ws_d1_1, R.id.ws_d1_2, R.id.ws_d1_3),
            intArrayOf(R.id.ws_d2_0, R.id.ws_d2_1, R.id.ws_d2_2, R.id.ws_d2_3),
            intArrayOf(R.id.ws_d3_0, R.id.ws_d3_1, R.id.ws_d3_2, R.id.ws_d3_3),
            intArrayOf(R.id.ws_d4_0, R.id.ws_d4_1, R.id.ws_d4_2, R.id.ws_d4_3),
            intArrayOf(R.id.ws_d5_0, R.id.ws_d5_1, R.id.ws_d5_2, R.id.ws_d5_3),
            intArrayOf(R.id.ws_d6_0, R.id.ws_d6_1, R.id.ws_d6_2, R.id.ws_d6_3),
        )

        val strip = snap?.optJSONArray("weekStrip")

        for (id in ids) {
            val rv = RemoteViews(context.packageName, R.layout.widget_weekly_strip)
            rv.setTextViewText(
                R.id.ws_title,
                if (staleDay) s(snap, "tapRefresh", "TAP TO REFRESH") else s(snap, "thisWeek", "THIS WEEK"),
            )
            rv.setOnClickPendingIntent(R.id.ws_root, openAppIntent(context, 4800 + id, "calendar"))

            for (i in 0..6) {
                val cell = strip?.optJSONObject(i)
                val rowDots = dotMatrix[i]
                if (cell == null) {
                    rv.setTextViewText(lblIds[i], "-")
                    rv.setTextViewText(numIds[i], "")
                    rv.setViewVisibility(chkIds[i], View.GONE)
                    rv.setViewVisibility(ovrIds[i], View.GONE)
                    for (k in 0..3) rv.setViewVisibility(rowDots[k], View.GONE)
                    rv.setViewVisibility(moreIds[i], View.GONE)
                    rv.setViewVisibility(emptyIds[i], View.VISIBLE)
                    rv.setImageViewResource(emptyIds[i], R.drawable.widget_dot_rest)
                    rv.setInt(boxIds[i], "setBackgroundResource", R.drawable.widget_day_normal)
                    continue
                }
                val isToday = !staleDay && cell.optBoolean("isToday", false)
                val status = cell.optString("status", "restDay")
                val hasOverride = cell.optBoolean("hasOverride", false)
                val dayLabel = cell.optString("dayLabel", cell.optString("dayLabel3", ""))
                rv.setTextViewText(lblIds[i], dayLabel)
                rv.setTextViewText(numIds[i], cell.optInt("dayNumber", 0).toString())

                // Exact parity with in-app Calendar _DayCell status backgrounds.
                val boxBg = when (status) {
                    "allTaken" -> if (isToday) R.drawable.widget_day_today_emerald else R.drawable.widget_day_emerald
                    "missed" -> if (isToday) R.drawable.widget_day_today_red else R.drawable.widget_day_red
                    "overdue", "partial" -> if (isToday) R.drawable.widget_day_today_amber else R.drawable.widget_day_amber
                    "takeToday", "upcomingTake" -> if (isToday) R.drawable.widget_day_today_navy else R.drawable.widget_day_navy
                    else -> if (isToday) R.drawable.widget_day_today else R.drawable.widget_day_normal
                }
                rv.setInt(boxIds[i], "setBackgroundResource", boxBg)
                rv.setTextColor(
                    numIds[i],
                    Color.parseColor(if (isToday) "#0F213B" else "#1E293B"),
                )

                // Corner markers matching in-app Calendar (✓ top-left when allTaken, ⇄ top-right when moved).
                rv.setViewVisibility(chkIds[i], if (status == "allTaken") View.VISIBLE else View.GONE)
                rv.setViewVisibility(ovrIds[i], if (hasOverride) View.VISIBLE else View.GONE)

                // Per-medicine colored dots (deduplicated, up to 4 dots or 3 + "+N").
                val dotColors = cell.optJSONArray("dotColors")
                val dotCount = dotColors?.length() ?: 0
                if (dotCount > 0) {
                    val showOverflow = dotCount > 4
                    val visibleCount = if (showOverflow) 3 else dotCount
                    val overflow = dotCount - visibleCount
                    rv.setViewVisibility(emptyIds[i], View.GONE)
                    for (k in 0..3) {
                        if (k < visibleCount) {
                            val colorInt = dotColors!!.optLong(k, 0xFF1F3F6BL).toInt()
                            rv.setViewVisibility(rowDots[k], View.VISIBLE)
                            rv.setImageViewResource(rowDots[k], R.drawable.widget_med_dot)
                            rv.setInt(rowDots[k], "setColorFilter", colorInt)
                        } else {
                            rv.setViewVisibility(rowDots[k], View.GONE)
                        }
                    }
                    if (overflow > 0) {
                        rv.setViewVisibility(moreIds[i], View.VISIBLE)
                        rv.setTextViewText(moreIds[i], "+$overflow")
                    } else {
                        rv.setViewVisibility(moreIds[i], View.GONE)
                    }
                } else {
                    for (k in 0..3) rv.setViewVisibility(rowDots[k], View.GONE)
                    rv.setViewVisibility(moreIds[i], View.GONE)
                    rv.setViewVisibility(emptyIds[i], View.VISIBLE)
                    rv.setImageViewResource(
                        emptyIds[i],
                        if (status == "paused") R.drawable.widget_dot_paused else R.drawable.widget_dot_rest,
                    )
                }
            }
            mgr.updateAppWidget(id, rv)
        }
    }
}
