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

    fun refreshAll(context: Context) {
        val mgr = AppWidgetManager.getInstance(context)
        val snap = SnapshotStore.readSnapshot(context)
        val actualTodayIso = isoFormat.format(Date())
        val staleDay = ActionLogModels.needsDayRollover(
            SnapshotStore.readSnapshotRaw(context),
            actualTodayIso,
        )

        updateBadgeWidgets(context, mgr, snap, staleDay)
        updateTodayStatusWidgets(context, mgr, snap, staleDay)
        updateTodayTomorrowWidgets(context, mgr, snap, staleDay)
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

    private fun statusPalette(status: String): Triple<Int, String, String> = when (status) {
        "allTaken" -> Triple(R.drawable.widget_bg_emerald, "DONE", "#07724E")
        "restDay" -> Triple(R.drawable.widget_bg_slate, "REST", "#4B6360")
        "paused" -> Triple(R.drawable.widget_bg_slate, "PAUSE", "#4B6360")
        "overdue", "missed" -> Triple(R.drawable.widget_bg_amber, "DUE!", "#9A5B02")
        "partial" -> Triple(R.drawable.widget_bg_teal, "TAKE", "#085C54")
        "takeToday", "upcomingTake" -> Triple(R.drawable.widget_bg_teal, "TAKE", "#085C54")
        "skipped" -> Triple(R.drawable.widget_bg_slate, "SKIP", "#4B6360")
        else -> Triple(R.drawable.widget_bg_card, "OPEN", "#0D7C72")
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
        val (bgRes, shortLabel, colorHex) = statusPalette(status)

        val glyph = when (status) {
            "allTaken" -> "✓"
            "restDay" -> "— "
            "paused" -> "II"
            "overdue", "missed" -> "!"
            "takeToday", "partial", "upcomingTake" -> if (pending > 0) "$pending" else "•"
            "skipped" -> "↷"
            else -> "+"
        }

        for (id in ids) {
            val rv = RemoteViews(context.packageName, R.layout.widget_status_badge)
            rv.setInt(R.id.badge_root, "setBackgroundResource", bgRes)
            rv.setTextViewText(R.id.badge_glyph, glyph.trim())
            rv.setTextColor(R.id.badge_glyph, Color.parseColor(colorHex))
            rv.setTextViewText(R.id.badge_label, if (staleDay) "TAP" else shortLabel)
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
            staleDay -> Triple(R.drawable.widget_bg_card, "NEW DAY", "#0D7C72")
            status == "allTaken" -> Triple(R.drawable.widget_bg_emerald, "ALL DONE ✓", "#07724E")
            status == "restDay" -> Triple(R.drawable.widget_bg_slate, "REST DAY", "#4B6360")
            status == "paused" -> Triple(R.drawable.widget_bg_slate, "PAUSED", "#4B6360")
            status == "overdue" || status == "missed" ->
                Triple(R.drawable.widget_bg_amber, "DOSE DUE", "#9A5B02")
            status == "skipped" -> Triple(R.drawable.widget_bg_slate, "SKIPPED", "#4B6360")
            status == "takeToday" || status == "partial" ->
                Triple(R.drawable.widget_bg_teal, "TAKE TODAY", "#085C54")
            else -> Triple(R.drawable.widget_bg_card, "SET UP", "#0D7C72")
        }

        val subtitle = when {
            staleDay -> "Tap to refresh today's schedule"
            nextDose != null -> {
                val n = nextDose.optString("medicineName", "Medicine")
                val t = nextDose.optString("timeLabel", "")
                val m = nextDose.optString("mealLabel", "")
                listOf(n, t, m).filter { it.isNotBlank() }.joinToString(" • ")
            }
            status == "allTaken" -> "Completed $taken of $total doses"
            status == "restDay" -> "No medicine scheduled today"
            status == "paused" -> "All medicines are paused"
            else -> "Open app to add a schedule"
        }

        for (id in ids) {
            val rv = RemoteViews(context.packageName, R.layout.widget_today_status)
            rv.setInt(R.id.ts_root, "setBackgroundResource", bgRes)
            rv.setTextViewText(R.id.ts_date, dateLabel.uppercase(Locale.US))
            rv.setTextViewText(R.id.ts_headline, headline)
            rv.setTextColor(R.id.ts_headline, Color.parseColor(headlineColor))
            rv.setTextViewText(R.id.ts_subtitle, subtitle)
            rv.setOnClickPendingIntent(R.id.ts_root, openAppIntent(context, 4200 + id, "today"))

            if (!staleDay && nextDose != null) {
                rv.setViewVisibility(R.id.ts_btn_taken, View.VISIBLE)
                rv.setOnClickPendingIntent(
                    R.id.ts_btn_taken,
                    markTakenIntent(context, 4300 + id, nextDose),
                )
            } else {
                rv.setViewVisibility(R.id.ts_btn_taken, View.GONE)
            }
            mgr.updateAppWidget(id, rv)
        }
    }

    private fun updateTodayTomorrowWidgets(
        context: Context,
        mgr: AppWidgetManager,
        snap: JSONObject?,
        staleDay: Boolean,
    ) {
        val ids = mgr.getAppWidgetIds(ComponentName(context, TodayTomorrowWidgetProvider::class.java))
        if (ids.isEmpty()) return

        val rowIds = intArrayOf(R.id.tt_row_1, R.id.tt_row_2, R.id.tt_row_3)
        val checkIds = intArrayOf(R.id.tt_check_1, R.id.tt_check_2, R.id.tt_check_3)
        val nameIds = intArrayOf(R.id.tt_name_1, R.id.tt_name_2, R.id.tt_name_3)
        val timeIds = intArrayOf(R.id.tt_time_1, R.id.tt_time_2, R.id.tt_time_3)

        val dateLabel = snap?.optString("todayDisplay", "Today") ?: "Today"
        val status = if (staleDay) "empty" else (snap?.optString("todayStatus", "empty") ?: "empty")
        val doses = if (staleDay) null else snap?.optJSONArray("todayDoses")
        val tomorrowSummary = if (staleDay) "Tap to refresh schedule" else
            (snap?.optString("tomorrowSummary", "Tomorrow: —") ?: "Tomorrow: —")

        val headerBadge = when (status) {
            "allTaken" -> "ALL DONE"
            "restDay" -> "REST DAY"
            "overdue", "missed" -> "DUE NOW"
            "takeToday", "partial" -> "TAKE TODAY"
            "paused" -> "PAUSED"
            else -> "REFRESH"
        }

        for (id in ids) {
            val rv = RemoteViews(context.packageName, R.layout.widget_today_tomorrow)
            rv.setTextViewText(R.id.tt_header_title, dateLabel)
            rv.setTextViewText(R.id.tt_header_badge, headerBadge)
            rv.setTextViewText(R.id.tt_tomorrow, tomorrowSummary)
            rv.setOnClickPendingIntent(R.id.tt_root, openAppIntent(context, 4400 + id, "today"))

            val count = doses?.length() ?: 0
            if (count == 0) {
                rv.setViewVisibility(R.id.tt_empty_msg, View.VISIBLE)
                rv.setTextViewText(
                    R.id.tt_empty_msg,
                    when {
                        staleDay -> "Tap to refresh today's medicines"
                        status == "restDay" -> "REST DAY — No medicine today"
                        status == "paused" -> "Schedules are paused"
                        else -> "Tap to add your first medicine"
                    },
                )
                for (r in 0..2) rv.setViewVisibility(rowIds[r], View.GONE)
            } else {
                rv.setViewVisibility(R.id.tt_empty_msg, View.GONE)
                for (r in 0..2) {
                    val d = if (r < count) doses?.optJSONObject(r) else null
                    if (d == null) {
                        rv.setViewVisibility(rowIds[r], View.GONE)
                        continue
                    }
                    rv.setViewVisibility(rowIds[r], View.VISIBLE)
                    val isTaken = d.optBoolean("isTaken", false)
                    val isSkipped = d.optBoolean("isSkipped", false)
                    rv.setTextViewText(nameIds[r], d.optString("medicineName", "Medicine"))
                    rv.setTextViewText(timeIds[r], d.optString("timeLabel", ""))
                    rv.setTextViewText(
                        checkIds[r],
                        when {
                            isTaken -> "✓"
                            isSkipped -> "↷"
                            else -> "○"
                        },
                    )
                    rv.setTextColor(
                        checkIds[r],
                        Color.parseColor(
                            when {
                                isTaken -> "#0E9F6E"
                                isSkipped -> "#5A6B73"
                                else -> "#0D7C72"
                            },
                        ),
                    )
                    rv.setTextColor(
                        nameIds[r],
                        Color.parseColor(if (isTaken) "#748A87" else "#102320"),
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
        val dotIds = intArrayOf(
            R.id.ws_dot_0, R.id.ws_dot_1, R.id.ws_dot_2, R.id.ws_dot_3,
            R.id.ws_dot_4, R.id.ws_dot_5, R.id.ws_dot_6,
        )

        val strip = snap?.optJSONArray("weekStrip")

        for (id in ids) {
            val rv = RemoteViews(context.packageName, R.layout.widget_weekly_strip)
            rv.setTextViewText(
                R.id.ws_title,
                if (staleDay) "THIS WEEK (TAP TO REFRESH)" else "THIS WEEK",
            )
            rv.setOnClickPendingIntent(R.id.ws_root, openAppIntent(context, 4800 + id, "calendar"))

            for (i in 0..6) {
                val cell = strip?.optJSONObject(i)
                if (cell == null) {
                    rv.setTextViewText(lblIds[i], "-")
                    rv.setTextViewText(numIds[i], "")
                    rv.setTextViewText(dotIds[i], "·")
                    continue
                }
                val isToday = !staleDay && cell.optBoolean("isToday", false)
                val status = cell.optString("status", "restDay")
                rv.setTextViewText(lblIds[i], cell.optString("dayLabel3", "").take(2))
                rv.setTextViewText(numIds[i], cell.optInt("dayNumber", 0).toString())

                val (symbol, colorHex) = when (status) {
                    "allTaken" -> Pair("✓", "#0E9F6E")
                    "missed" -> Pair("•", "#C81E1E")
                    "overdue", "partial" -> Pair("•", "#C27803")
                    "takeToday", "upcomingTake" -> Pair("●", "#0D7C72")
                    "skipped" -> Pair("↷", "#5A6B73")
                    else -> Pair("—", "#9AAAB0")
                }
                rv.setTextViewText(dotIds[i], symbol)
                rv.setTextColor(dotIds[i], Color.parseColor(colorHex))
                rv.setInt(
                    boxIds[i],
                    "setBackgroundResource",
                    if (isToday) R.drawable.widget_day_today else R.drawable.widget_day_normal,
                )
            }
            mgr.updateAppWidget(id, rv)
        }
    }
}
