package com.mondallabs.medicinereminder.widgets

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.net.Uri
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
import java.util.Calendar
import java.util.Date
import java.util.Locale

object WidgetRenderer {

    private data class ResolvedState(
        val snap: JSONObject?,
        val staleDay: Boolean,
        val isDark: Boolean,
    )

    private fun resolveState(context: Context): ResolvedState {
        val rawSnap = SnapshotStore.readSnapshotRaw(context)
        val todayIso = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val cal = Calendar.getInstance()
        val nowMin = cal.get(Calendar.HOUR_OF_DAY) * 60 + cal.get(Calendar.MINUTE)
        val snap = ActionLogModels.resolveSnapshotForDate(rawSnap, todayIso, nowMin)
        val staleDay = snap == null || ActionLogModels.needsDayRollover(snap, todayIso)
        val isDark = snap?.optBoolean("isDarkMode", false) == true
        return ResolvedState(snap, staleDay, isDark)
    }

    private fun s(snap: JSONObject?, key: String, fallback: String): String {
        val map = snap?.optJSONObject("strings") ?: return fallback
        return map.optString(key, "").takeIf { it.isNotBlank() } ?: fallback
    }

    fun refreshAll(context: Context) {
        val mgr = AppWidgetManager.getInstance(context)
        val state = resolveState(context)

        val badgeIds = mgr.getAppWidgetIds(ComponentName(context, StatusBadgeWidgetProvider::class.java))
        if (badgeIds.isNotEmpty()) renderBadgeWidgets(context, mgr, badgeIds, state)

        val statusIds = mgr.getAppWidgetIds(ComponentName(context, TodayStatusWidgetProvider::class.java))
        if (statusIds.isNotEmpty()) renderTodayStatusWidgets(context, mgr, statusIds, state)

        val listIds = mgr.getAppWidgetIds(ComponentName(context, TodayTomorrowWidgetProvider::class.java))
        if (listIds.isNotEmpty()) renderTodayScheduleWidgets(context, mgr, listIds, state)

        val weekIds = mgr.getAppWidgetIds(ComponentName(context, WeeklyStripWidgetProvider::class.java))
        if (weekIds.isNotEmpty()) renderWeeklyStripWidgets(context, mgr, weekIds, state)
    }

    fun refreshBadgeIds(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        if (ids.isEmpty()) return
        renderBadgeWidgets(context, mgr, ids, resolveState(context))
    }

    fun refreshTodayStatusIds(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        if (ids.isEmpty()) return
        renderTodayStatusWidgets(context, mgr, ids, resolveState(context))
    }

    fun refreshTodayScheduleIds(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        if (ids.isEmpty()) return
        renderTodayScheduleWidgets(context, mgr, ids, resolveState(context))
    }

    fun refreshWeeklyStripIds(context: Context, mgr: AppWidgetManager, ids: IntArray) {
        if (ids.isEmpty()) return
        renderWeeklyStripWidgets(context, mgr, ids, resolveState(context))
    }

    private fun openAppIntent(
        context: Context,
        widgetKind: String,
        widgetId: Int,
        slot: Int,
        tab: String = "today",
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            data = Uri.parse("medr://widget/open/$widgetKind/$widgetId/$slot/$tab")
            putExtra("open_tab", tab)
        }
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun markTakenIntent(
        context: Context,
        widgetKind: String,
        widgetId: Int,
        slot: Int,
        dose: JSONObject,
    ): PendingIntent {
        val intent = Intent(context, MedicineActionReceiver::class.java).apply {
            action = AlarmScheduler.ACTION_MARK_TAKEN
            data = Uri.parse("medr://widget/take/$widgetKind/$widgetId/$slot")
            putExtra(AlarmScheduler.EXTRA_MED_ID, dose.optString("medicineId"))
            putExtra(AlarmScheduler.EXTRA_DATE_ISO, dose.optString("dateIso"))
            putExtra(AlarmScheduler.EXTRA_TIME_ISO, dose.optString("timeIso"))
            putExtra(AlarmScheduler.EXTRA_SOURCE, "widget")
        }
        return PendingIntent.getBroadcast(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun badgeStyle(snap: JSONObject?, status: String, isDark: Boolean): Triple<Int, String, String> =
        when (status) {
            "allTaken" -> Triple(
                if (isDark) R.drawable.widget_bg_emerald_dark else R.drawable.widget_bg_emerald,
                s(snap, "badgeDone", "DONE"),
                if (isDark) "#6EE7B7" else "#07724E",
            )
            "restDay" -> Triple(
                if (isDark) R.drawable.widget_bg_slate_dark else R.drawable.widget_bg_slate,
                s(snap, "badgeRest", "REST"),
                if (isDark) "#CBD5E1" else "#52657A",
            )
            "paused" -> Triple(
                if (isDark) R.drawable.widget_bg_slate_dark else R.drawable.widget_bg_slate,
                s(snap, "badgePause", "PAUSE"),
                if (isDark) "#CBD5E1" else "#52657A",
            )
            "overdue", "missed" -> Triple(
                if (isDark) R.drawable.widget_bg_amber_dark else R.drawable.widget_bg_amber,
                s(snap, "badgeDue", "DUE!"),
                if (isDark) "#FCD34D" else "#92400E",
            )
            "partial", "takeToday", "upcomingTake" -> Triple(
                if (isDark) R.drawable.widget_bg_navy_dark else R.drawable.widget_bg_teal,
                s(snap, "badgeTake", "TAKE"),
                if (isDark) "#F8FAFC" else "#0F213B",
            )
            "skipped" -> Triple(
                if (isDark) R.drawable.widget_bg_slate_dark else R.drawable.widget_bg_slate,
                s(snap, "badgeSkip", "SKIP"),
                if (isDark) "#CBD5E1" else "#52657A",
            )
            else -> Triple(
                if (isDark) R.drawable.widget_bg_card_dark else R.drawable.widget_bg_card,
                s(snap, "badgeOpen", "OPEN"),
                if (isDark) "#FFB199" else "#1F3F6B",
            )
        }

    private fun renderBadgeWidgets(
        context: Context,
        mgr: AppWidgetManager,
        ids: IntArray,
        state: ResolvedState,
    ) {
        val snap = state.snap
        val staleDay = state.staleDay
        val isDark = state.isDark
        val status = if (staleDay) "empty" else (snap?.optString("todayStatus", "empty") ?: "empty")
        val pending = snap?.optInt("todayPending", 0) ?: 0
        val (bgRes, shortLabel, colorHex) = badgeStyle(snap, status, isDark)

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
            rv.setOnClickPendingIntent(R.id.badge_root, openAppIntent(context, "badge", id, 0, "today"))
            mgr.updateAppWidget(id, rv)
        }
    }

    private fun renderTodayStatusWidgets(
        context: Context,
        mgr: AppWidgetManager,
        ids: IntArray,
        state: ResolvedState,
    ) {
        val snap = state.snap
        val staleDay = state.staleDay
        val isDark = state.isDark
        val status = if (staleDay) "empty" else (snap?.optString("todayStatus", "empty") ?: "empty")
        val dateLabel = if (staleDay) "" else (snap?.optString("todayDisplay", "Today") ?: "Today")
        val nextDose = snap?.optJSONObject("nextDose")
        val taken = snap?.optInt("todayTaken", 0) ?: 0
        val total = snap?.optInt("todayTotal", 0) ?: 0
        val inkColor = if (isDark) "#F1F5F9" else "#0F213B"
        val subColor = if (isDark) "#CBD5E1" else "#52657A"
        val accentColor = if (isDark) "#FFB199" else "#1F3F6B"

        val (bgRes, headline, headlineColor) = when {
            staleDay -> Triple(
                if (isDark) R.drawable.widget_bg_card_dark else R.drawable.widget_bg_card,
                s(snap, "newDay", "NEW DAY"),
                accentColor,
            )
            status == "allTaken" -> Triple(
                if (isDark) R.drawable.widget_bg_emerald_dark else R.drawable.widget_bg_emerald,
                s(snap, "allDone", "ALL DONE ✓"),
                if (isDark) "#6EE7B7" else "#07724E",
            )
            status == "restDay" -> Triple(
                if (isDark) R.drawable.widget_bg_slate_dark else R.drawable.widget_bg_slate,
                s(snap, "restDay", "REST DAY"),
                subColor,
            )
            status == "paused" -> Triple(
                if (isDark) R.drawable.widget_bg_slate_dark else R.drawable.widget_bg_slate,
                s(snap, "paused", "PAUSED"),
                subColor,
            )
            status == "overdue" || status == "missed" -> Triple(
                if (isDark) R.drawable.widget_bg_amber_dark else R.drawable.widget_bg_amber,
                s(snap, "doseDue", "DOSE DUE"),
                if (isDark) "#FCD34D" else "#92400E",
            )
            status == "skipped" -> Triple(
                if (isDark) R.drawable.widget_bg_slate_dark else R.drawable.widget_bg_slate,
                s(snap, "skipped", "SKIPPED"),
                subColor,
            )
            status == "takeToday" || status == "partial" -> Triple(
                if (isDark) R.drawable.widget_bg_navy_dark else R.drawable.widget_bg_teal,
                s(snap, "takeToday", "TAKE TODAY"),
                inkColor,
            )
            else -> Triple(
                if (isDark) R.drawable.widget_bg_card_dark else R.drawable.widget_bg_card,
                s(snap, "setUp", "SET UP"),
                accentColor,
            )
        }

        for (id in ids) {
            val rv = RemoteViews(context.packageName, R.layout.widget_today_status)
            rv.setInt(R.id.ts_root, "setBackgroundResource", bgRes)
            rv.setViewVisibility(R.id.ts_date, if (dateLabel.isNotBlank()) View.VISIBLE else View.GONE)
            rv.setTextViewText(R.id.ts_date, dateLabel)
            rv.setTextColor(R.id.ts_date, Color.parseColor(subColor))
            rv.setTextViewText(R.id.ts_headline, headline)
            rv.setTextColor(R.id.ts_headline, Color.parseColor(headlineColor))
            rv.setOnClickPendingIntent(R.id.ts_root, openAppIntent(context, "status", id, 0, "today"))

            if (!staleDay && nextDose != null) {
                val medName = nextDose.optString("medicineName", s(snap, "defaultMedName", "Medicine"))
                val timeLabel = nextDose.optString("timeLabel", "")
                val dosage = nextDose.optString("dosageLabel", "")
                val meal = nextDose.optString("mealLabel", "")
                val meta = listOf(dosage, meal).filter { it.isNotBlank() }.joinToString(" • ")

                rv.setViewVisibility(R.id.ts_med_name, View.VISIBLE)
                rv.setTextViewText(R.id.ts_med_name, medName)
                rv.setTextColor(R.id.ts_med_name, Color.parseColor(inkColor))

                rv.setViewVisibility(R.id.ts_med_time, if (timeLabel.isNotBlank()) View.VISIBLE else View.GONE)
                rv.setTextViewText(R.id.ts_med_time, timeLabel)
                rv.setTextColor(R.id.ts_med_time, Color.parseColor(accentColor))

                rv.setViewVisibility(R.id.ts_med_meta, if (meta.isNotBlank()) View.VISIBLE else View.GONE)
                rv.setTextViewText(R.id.ts_med_meta, meta)
                rv.setTextColor(R.id.ts_med_meta, Color.parseColor(subColor))

                rv.setViewVisibility(R.id.ts_btn_taken, View.VISIBLE)
                rv.setTextViewText(R.id.ts_btn_taken_label, s(snap, "markTaken", "MARK TAKEN"))
                rv.setOnClickPendingIntent(
                    R.id.ts_btn_taken,
                    markTakenIntent(context, "status", id, 0, nextDose),
                )
            } else {
                rv.setViewVisibility(R.id.ts_med_name, View.GONE)
                rv.setViewVisibility(R.id.ts_med_time, View.GONE)
                rv.setViewVisibility(R.id.ts_med_meta, View.VISIBLE)
                rv.setTextColor(R.id.ts_med_meta, Color.parseColor(subColor))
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

    private fun renderTodayScheduleWidgets(
        context: Context,
        mgr: AppWidgetManager,
        ids: IntArray,
        state: ResolvedState,
    ) {
        val snap = state.snap
        val staleDay = state.staleDay
        val isDark = state.isDark

        val rowIds = intArrayOf(R.id.tt_row_1, R.id.tt_row_2, R.id.tt_row_3, R.id.tt_row_4)
        val checkIds = intArrayOf(R.id.tt_check_1, R.id.tt_check_2, R.id.tt_check_3, R.id.tt_check_4)
        val nameIds = intArrayOf(R.id.tt_name_1, R.id.tt_name_2, R.id.tt_name_3, R.id.tt_name_4)
        val metaIds = intArrayOf(R.id.tt_meta_1, R.id.tt_meta_2, R.id.tt_meta_3, R.id.tt_meta_4)
        val timeIds = intArrayOf(R.id.tt_time_1, R.id.tt_time_2, R.id.tt_time_3, R.id.tt_time_4)

        val dateLabel = if (staleDay) {
            s(snap, "newDay", "NEW DAY")
        } else {
            snap?.optString("todayDisplay", "Today") ?: "Today"
        }
        val status = if (staleDay) "empty" else (snap?.optString("todayStatus", "empty") ?: "empty")
        val doses = if (staleDay) null else snap?.optJSONArray("todayDoses")
        val total = snap?.optInt("todayTotal", doses?.length() ?: 0) ?: 0
        val taken = snap?.optInt("todayTaken", 0) ?: 0
        val pending = snap?.optInt("todayPending", 0) ?: 0

        val headerBadge = when {
            staleDay -> s(snap, "badgeOpen", "OPEN")
            status == "allTaken" -> s(snap, "allDone", "ALL DONE")
            status == "restDay" -> s(snap, "restDay", "REST DAY")
            status == "overdue" || status == "missed" -> s(snap, "doseDue", "DUE NOW")
            status == "takeToday" || status == "partial" -> s(snap, "takeToday", "TAKE TODAY")
            status == "paused" -> s(snap, "paused", "PAUSED")
            else -> s(snap, "badgeOpen", "OPEN")
        }

        val inkColor = if (isDark) "#F1F5F9" else "#0F213B"
        val mutedColor = if (isDark) "#94A3B8" else "#64748B"
        val subColor = if (isDark) "#CBD5E1" else "#52657A"
        val subMuted = if (isDark) "#64748B" else "#94A3B8"
        val chipBg = if (isDark) R.drawable.widget_time_chip_dark else R.drawable.widget_time_chip
        val chipFg = if (isDark) "#FFB199" else "#1F3F6B"

        for (id in ids) {
            val rv = RemoteViews(context.packageName, R.layout.widget_today_tomorrow)
            rv.setInt(
                R.id.tt_root,
                "setBackgroundResource",
                if (isDark) R.drawable.widget_bg_card_dark else R.drawable.widget_bg_card,
            )
            rv.setTextViewText(R.id.tt_header_title, dateLabel)
            rv.setTextColor(R.id.tt_header_title, Color.parseColor(inkColor))
            rv.setTextViewText(R.id.tt_header_badge, headerBadge)
            rv.setInt(
                R.id.tt_header_badge,
                "setBackgroundResource",
                if (isDark) R.drawable.widget_badge_pill_dark else R.drawable.widget_badge_pill,
            )
            rv.setTextColor(R.id.tt_header_badge, Color.parseColor(if (isDark) "#F1F5F9" else "#0F213B"))
            rv.setOnClickPendingIntent(R.id.tt_root, openAppIntent(context, "list", id, 0, "today"))

            val count = doses?.length() ?: 0
            if (count == 0) {
                rv.setViewVisibility(R.id.tt_empty_msg, View.VISIBLE)
                rv.setTextColor(R.id.tt_empty_msg, Color.parseColor(subColor))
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
                    val isDone = isTaken || isSkipped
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

                    rv.setTextViewText(nameIds[r], d.optString("medicineName", s(snap, "defaultMedName", "Medicine")))
                    rv.setTextViewText(metaIds[r], metaText)
                    rv.setViewVisibility(metaIds[r], if (metaText.isNotBlank()) View.VISIBLE else View.GONE)
                    rv.setTextViewText(timeIds[r], d.optString("timeLabel", ""))
                    rv.setInt(timeIds[r], "setBackgroundResource", chipBg)
                    rv.setTextColor(timeIds[r], Color.parseColor(chipFg))
                    rv.setImageViewResource(
                        checkIds[r],
                        when {
                            isTaken -> R.drawable.widget_check_done
                            isSkipped -> R.drawable.widget_check_skipped
                            else -> R.drawable.widget_check_pending
                        },
                    )
                    rv.setTextColor(nameIds[r], Color.parseColor(if (isDone) mutedColor else inkColor))
                    rv.setTextColor(metaIds[r], Color.parseColor(if (isDone) subMuted else subColor))
                    if (!isDone) {
                        rv.setOnClickPendingIntent(
                            rowIds[r],
                            markTakenIntent(context, "list", id, r, d),
                        )
                    } else {
                        rv.setOnClickPendingIntent(
                            rowIds[r],
                            openAppIntent(context, "list", id, r, "today"),
                        )
                    }
                }
                val displayTotal = maxOf(total, count)
                val footerText = when {
                    displayTotal > 4 -> s(snap, "moreDosesFmt", "+{n} more in app")
                        .replace("{n}", (displayTotal - 4).toString())
                    status == "allTaken" -> "${s(snap, "allDoneSubtitle", "All doses completed")} ($taken/$displayTotal)"
                    pending > 0 -> "$taken/$displayTotal • ${s(snap, "tapToMarkHint", "Tap a dose to mark taken")}"
                    else -> ""
                }
                rv.setViewVisibility(R.id.tt_footer, if (footerText.isNotBlank()) View.VISIBLE else View.GONE)
                rv.setTextViewText(R.id.tt_footer, footerText)
                rv.setTextColor(R.id.tt_footer, Color.parseColor(mutedColor))
            }
            mgr.updateAppWidget(id, rv)
        }
    }

    private fun renderWeeklyStripWidgets(
        context: Context,
        mgr: AppWidgetManager,
        ids: IntArray,
        state: ResolvedState,
    ) {
        val snap = state.snap
        val staleDay = state.staleDay
        val isDark = state.isDark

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
        val titleColor = if (isDark) "#CBD5E1" else "#52657A"
        val lblColor = if (isDark) "#94A3B8" else "#52657A"
        val numTodayColor = if (isDark) "#FFFFFF" else "#0F213B"
        val numColor = if (isDark) "#E2E8F0" else "#1E293B"

        for (id in ids) {
            val rv = RemoteViews(context.packageName, R.layout.widget_weekly_strip)
            rv.setInt(
                R.id.ws_root,
                "setBackgroundResource",
                if (isDark) R.drawable.widget_bg_card_dark else R.drawable.widget_bg_card,
            )
            rv.setTextViewText(
                R.id.ws_title,
                if (staleDay) s(snap, "tapRefresh", "TAP TO REFRESH") else s(snap, "thisWeek", "THIS WEEK"),
            )
            rv.setTextColor(R.id.ws_title, Color.parseColor(titleColor))
            rv.setOnClickPendingIntent(R.id.ws_root, openAppIntent(context, "week", id, 0, "calendar"))

            for (i in 0..6) {
                val cell = strip?.optJSONObject(i)
                val rowDots = dotMatrix[i]
                rv.setTextColor(lblIds[i], Color.parseColor(lblColor))
                rv.setTextColor(moreIds[i], Color.parseColor(lblColor))
                if (cell == null) {
                    rv.setTextViewText(lblIds[i], "-")
                    rv.setTextViewText(numIds[i], "")
                    rv.setViewVisibility(chkIds[i], View.GONE)
                    rv.setViewVisibility(ovrIds[i], View.GONE)
                    for (k in 0..3) rv.setViewVisibility(rowDots[k], View.GONE)
                    rv.setViewVisibility(moreIds[i], View.GONE)
                    rv.setViewVisibility(emptyIds[i], View.VISIBLE)
                    rv.setImageViewResource(emptyIds[i], R.drawable.widget_dot_rest)
                    rv.setInt(
                        boxIds[i],
                        "setBackgroundResource",
                        if (isDark) R.drawable.widget_day_normal_dark else R.drawable.widget_day_normal,
                    )
                    continue
                }
                val isToday = !staleDay && cell.optBoolean("isToday", false)
                val status = cell.optString("status", "restDay")
                val hasOverride = cell.optBoolean("hasOverride", false)
                val dayLabel = cell.optString("dayLabel", cell.optString("dayLabel3", ""))
                rv.setTextViewText(lblIds[i], dayLabel)
                rv.setTextViewText(numIds[i], cell.optInt("dayNumber", 0).toString())

                val boxBg = if (isDark) {
                    when (status) {
                        "allTaken" -> if (isToday) R.drawable.widget_day_today_emerald_dark else R.drawable.widget_day_emerald_dark
                        "missed" -> if (isToday) R.drawable.widget_day_today_red_dark else R.drawable.widget_day_red_dark
                        "overdue", "partial" -> if (isToday) R.drawable.widget_day_today_amber_dark else R.drawable.widget_day_amber_dark
                        "takeToday", "upcomingTake" -> if (isToday) R.drawable.widget_day_today_navy_dark else R.drawable.widget_day_navy_dark
                        else -> if (isToday) R.drawable.widget_day_today_dark else R.drawable.widget_day_normal_dark
                    }
                } else {
                    when (status) {
                        "allTaken" -> if (isToday) R.drawable.widget_day_today_emerald else R.drawable.widget_day_emerald
                        "missed" -> if (isToday) R.drawable.widget_day_today_red else R.drawable.widget_day_red
                        "overdue", "partial" -> if (isToday) R.drawable.widget_day_today_amber else R.drawable.widget_day_amber
                        "takeToday", "upcomingTake" -> if (isToday) R.drawable.widget_day_today_navy else R.drawable.widget_day_navy
                        else -> if (isToday) R.drawable.widget_day_today else R.drawable.widget_day_normal
                    }
                }
                rv.setInt(boxIds[i], "setBackgroundResource", boxBg)
                rv.setTextColor(numIds[i], Color.parseColor(if (isToday) numTodayColor else numColor))

                rv.setViewVisibility(chkIds[i], if (status == "allTaken") View.VISIBLE else View.GONE)
                rv.setViewVisibility(ovrIds[i], if (hasOverride) View.VISIBLE else View.GONE)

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
