package com.mondallabs.medicinereminder.alarm

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import com.mondallabs.medicinereminder.MainActivity
import com.mondallabs.medicinereminder.R
import com.mondallabs.medicinereminder.data.ActionLogModels
import com.mondallabs.medicinereminder.data.SnapshotStore
import com.mondallabs.medicinereminder.widgets.WidgetRenderer
import org.json.JSONArray
import java.util.UUID

/**
 * Single ultra-fast native handler for:
 * - Scheduled alarm / notification / nag firing (groups same-time full-screen alarms cleanly!)
 * - Instant `Taken`, `Mark All Taken`, `Snooze`, `Snooze All`, and `Skip` actions
 * - Midnight `00:00:05` rollover widget refresh
 */
class MedicineActionReceiver : BroadcastReceiver() {
    companion object {
        private const val GROUP_NOTIF_ID = 108

        fun postFallbackReminder(
            context: Context,
            notifId: Int,
            medId: String,
            medName: String,
            dosage: String,
            meal: String,
            dateIso: String,
            timeIso: String,
            snoozeMin: Int,
            sticky: Boolean,
            photoRel: String,
            groupItemsJson: String = "",
        ) {
            val receiver = MedicineActionReceiver()
            val snap = SnapshotStore.readSnapshot(context)
            val isBn = snap?.optString("localeCode", "en") == "bn"
            val strMap = snap?.optJSONObject("strings")
            val items = AlarmGroupingModels.parseItemsSafely(groupItemsJson)
            if (items.length() >= 2) {
                receiver.postGroupedNotification(
                    context = context,
                    notifId = if (notifId > 0) notifId else GROUP_NOTIF_ID,
                    channelId = if (sticky) AlarmScheduler.CHANNEL_STICKY_SILENT else AlarmScheduler.CHANNEL_STANDARD,
                    items = items,
                    snoozeMin = AlarmGroupingModels.computeShortestSnoozeMinutes(items, snoozeMin),
                    sticky = sticky,
                    silent = true,
                )
                return
            }
            val title = strMap?.optString("alarmHeader", "")?.takeIf { it.isNotBlank() }
                ?.let { if (isBn) "$medName খাওয়ার সময় হয়েছে" else "Time for $medName" }
                ?: if (isBn) "$medName খাওয়ার সময় হয়েছে" else "Time for $medName"
            val body = listOf(dosage, meal).filter { it.isNotBlank() }.joinToString(" • ")
            receiver.postNotification(
                context = context,
                notifId = notifId,
                channelId = if (sticky) AlarmScheduler.CHANNEL_STICKY_SILENT else AlarmScheduler.CHANNEL_STANDARD,
                title = title,
                body = body,
                medId = medId,
                medName = medName,
                dosage = dosage,
                meal = meal,
                dateIso = dateIso,
                timeIso = timeIso,
                snoozeMin = snoozeMin,
                fullScreen = true,
                sticky = sticky,
                photoRel = photoRel,
                silent = true,
            )
        }
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        AlarmScheduler.ensureChannels(context)

        when (action) {
            AlarmScheduler.ACTION_FIRE_ALARM -> handleFire(context, intent)
            AlarmScheduler.ACTION_MARK_TAKEN -> handleDoseAction(context, intent, "taken")
            AlarmScheduler.ACTION_MARK_ALL_TAKEN -> handleMarkAllTaken(context, intent)
            AlarmScheduler.ACTION_SKIP -> handleDoseAction(context, intent, "skipped")
            AlarmScheduler.ACTION_SNOOZE -> handleSnooze(context, intent)
            AlarmScheduler.ACTION_SNOOZE_ALL -> handleSnoozeAll(context, intent)
            AlarmScheduler.ACTION_MIDNIGHT -> {
                WidgetRenderer.refreshAll(context)
                AlarmScheduler.scheduleMidnightRollover(context)
            }
        }
    }

    private fun handleFire(context: Context, intent: Intent) {
        val medId = intent.getStringExtra(AlarmScheduler.EXTRA_MED_ID) ?: return
        val dateIso = intent.getStringExtra(AlarmScheduler.EXTRA_DATE_ISO) ?: return
        val timeIso = intent.getStringExtra(AlarmScheduler.EXTRA_TIME_ISO) ?: return

        val snap = SnapshotStore.readSnapshot(context)
        val isBn = snap?.optString("localeCode", "en") == "bn"
        if (ActionLogModels.isDoseCompleted(snap, medId, dateIso, timeIso)) {
            return
        }

        val notifId = intent.getIntExtra(AlarmScheduler.EXTRA_NOTIF_ID, 200)
        val role = intent.getStringExtra(AlarmScheduler.EXTRA_ROLE) ?: "primary"
        val medName = intent.getStringExtra(AlarmScheduler.EXTRA_MED_NAME)
            ?: (if (isBn) "ওষুধ" else "Medicine")
        val dosage = intent.getStringExtra(AlarmScheduler.EXTRA_DOSAGE) ?: ""
        val meal = intent.getStringExtra(AlarmScheduler.EXTRA_MEAL) ?: ""
        val title = intent.getStringExtra(AlarmScheduler.EXTRA_TITLE)
            ?: (if (isBn) "$medName খাওয়ার সময় হয়েছে" else "Time for $medName")
        val body = intent.getStringExtra(AlarmScheduler.EXTRA_BODY) ?: meal
        val fullScreen = intent.getBooleanExtra(AlarmScheduler.EXTRA_FULL_SCREEN, false)
        val sticky = intent.getBooleanExtra(AlarmScheduler.EXTRA_STICKY, false)
        val snoozeMin = intent.getIntExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, 15).coerceIn(5, 120)
        val photoRel = intent.getStringExtra(AlarmScheduler.EXTRA_PHOTO_REL) ?: ""

        // Keep follow-up auto-nags separate per medicine per user decision.
        if (role != "nag") {
            val fallbackItem = AlarmGroupingModels.itemToJson(
                notifId = notifId,
                role = role,
                medId = medId,
                medName = medName,
                dosage = dosage,
                meal = meal,
                dateIso = dateIso,
                timeIso = timeIso,
                snoozeMin = snoozeMin,
                fullScreen = fullScreen,
                sticky = sticky,
                photoRel = photoRel,
            )
            val planned = SnapshotStore.readPlannedAlarms(context)
            val group = AlarmGroupingModels.buildGroupForSlot(
                plannedAlarms = planned,
                snapshot = snap,
                dateIso = dateIso,
                timeIso = timeIso,
                fallbackItem = fallbackItem,
            )
            if (group.length() == 0) return

            if (AlarmGroupingModels.shouldLaunchGroupedFullScreen(group)) {
                val slotKey = "$dateIso|$timeIso"
                if (!SnapshotStore.tryClaimGroupFire(context, slotKey)) {
                    // Another broadcast from the exact same second already launched the combined screen.
                    return
                }
                val isGrouped = group.length() >= 2
                val groupSnooze = AlarmGroupingModels.computeShortestSnoozeMinutes(group, snoozeMin)
                val anySticky = AlarmGroupingModels.hasAnySticky(group)
                val strMap = snap?.optJSONObject("strings")
                val groupTitle = if (isGrouped) {
                    AlarmGroupingModels.groupSummaryTitle(group, isBn, strMap)
                } else {
                    title
                }
                val groupBody = if (isGrouped) {
                    AlarmGroupingModels.groupSummaryBody(group)
                } else {
                    body
                }
                val groupJson = group.toString()
                val first = group.optJSONObject(0) ?: fallbackItem

                val fsIntent = Intent(context, AlarmAlertActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    putExtra(AlarmScheduler.EXTRA_NOTIF_ID, if (isGrouped) GROUP_NOTIF_ID else notifId)
                    putExtra(AlarmScheduler.EXTRA_MED_ID, first.optString("medicineId", medId))
                    putExtra(AlarmScheduler.EXTRA_MED_NAME, first.optString("medicineName", medName))
                    putExtra(AlarmScheduler.EXTRA_DOSAGE, first.optString("dosageLabel", dosage))
                    putExtra(AlarmScheduler.EXTRA_MEAL, first.optString("mealLabel", meal))
                    putExtra(AlarmScheduler.EXTRA_DATE_ISO, dateIso)
                    putExtra(AlarmScheduler.EXTRA_TIME_ISO, timeIso)
                    putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, groupSnooze)
                    putExtra(AlarmScheduler.EXTRA_STICKY, anySticky)
                    putExtra(AlarmScheduler.EXTRA_PHOTO_REL, first.optString("photoRelPath", photoRel))
                    putExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON, groupJson)
                }
                try {
                    AlarmSoundService.start(
                        context = context,
                        title = groupTitle,
                        body = groupBody,
                        notifId = if (isGrouped) GROUP_NOTIF_ID else notifId,
                        medId = first.optString("medicineId", medId),
                        medName = first.optString("medicineName", medName),
                        dosage = first.optString("dosageLabel", dosage),
                        meal = first.optString("mealLabel", meal),
                        dateIso = dateIso,
                        timeIso = timeIso,
                        snoozeMin = groupSnooze,
                        sticky = anySticky,
                        photoRel = first.optString("photoRelPath", photoRel),
                        groupItemsJson = groupJson,
                    )
                    context.startActivity(fsIntent)
                } catch (_: Throwable) {
                    if (isGrouped) {
                        postGroupedNotification(
                            context, GROUP_NOTIF_ID, AlarmScheduler.CHANNEL_ALARM,
                            group, groupSnooze, anySticky, silent = false,
                        )
                    } else {
                        postNotification(
                            context, notifId, AlarmScheduler.CHANNEL_ALARM, title, body,
                            medId, medName, dosage, meal, dateIso, timeIso,
                            groupSnooze, true, anySticky, photoRel,
                        )
                    }
                }
                if (anySticky) {
                    if (isGrouped) {
                        postGroupedNotification(
                            context, GROUP_NOTIF_ID, AlarmScheduler.CHANNEL_STICKY_SILENT,
                            group, groupSnooze, sticky = true, silent = true,
                        )
                    } else {
                        postNotification(
                            context, notifId, AlarmScheduler.CHANNEL_STICKY_SILENT, title, body,
                            medId, medName, dosage, meal, dateIso, timeIso,
                            groupSnooze, true, true, photoRel, silent = true,
                        )
                    }
                }
                return
            }
        }

        val channelId = when {
            role == "nag" -> AlarmScheduler.CHANNEL_NAG
            sticky -> AlarmScheduler.CHANNEL_STICKY
            else -> AlarmScheduler.CHANNEL_STANDARD
        }

        postNotification(
            context, notifId, channelId, title, body,
            medId, medName, dosage, meal, dateIso, timeIso,
            snoozeMin, false, sticky, photoRel,
        )
    }

    internal fun postGroupedNotification(
        context: Context,
        notifId: Int,
        channelId: String,
        items: JSONArray,
        snoozeMin: Int,
        sticky: Boolean,
        silent: Boolean,
    ) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val snap = SnapshotStore.readSnapshot(context)
        val isBn = snap?.optString("localeCode", "en") == "bn"
        val hideOnLock = snap?.optBoolean("hideOnLockScreen", false) == true
        val strMap = snap?.optJSONObject("strings")
        val groupJson = items.toString()
        val title = AlarmGroupingModels.groupSummaryTitle(items, isBn, strMap)
        val body = AlarmGroupingModels.groupSummaryBody(items)

        val openIntent = PendingIntent.getActivity(
            context,
            notifId,
            Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                data = Uri.parse("medr://open/group/$notifId")
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val takenAllIntent = PendingIntent.getBroadcast(
            context,
            notifId,
            Intent(context, MedicineActionReceiver::class.java).apply {
                action = AlarmScheduler.ACTION_MARK_ALL_TAKEN
                data = Uri.parse("medr://action/taken_all/$notifId")
                putExtra(AlarmScheduler.EXTRA_NOTIF_ID, notifId)
                putExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON, groupJson)
                putExtra(AlarmScheduler.EXTRA_SOURCE, "notification")
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val snoozeAllIntent = PendingIntent.getBroadcast(
            context,
            notifId,
            Intent(context, MedicineActionReceiver::class.java).apply {
                action = AlarmScheduler.ACTION_SNOOZE_ALL
                data = Uri.parse("medr://action/snooze_all/$notifId")
                putExtra(AlarmScheduler.EXTRA_NOTIF_ID, notifId)
                putExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON, groupJson)
                putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, snoozeMin)
                putExtra(AlarmScheduler.EXTRA_SOURCE, "notification")
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val takenAllLabel = strMap?.optString("notifMarkAllBtn", "")?.takeIf { it.isNotBlank() }
            ?: if (isBn) "সবগুলো খেয়েছি" else "MARK ALL TAKEN"
        val snoozeAllFmt = strMap?.optString("notifSnoozeAllFmt", "")?.takeIf { it.isNotBlank() }
        val snoozeAllLabel = snoozeAllFmt?.replace("{min}", snoozeMin.toString())
            ?: if (isBn) "সবগুলো $snoozeMin মি. পরে" else "Snooze ALL ${snoozeMin}m"

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_pill)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(openIntent)
            .setOngoing(sticky)
            .setAutoCancel(!sticky)
            .setColor(0xFF0F213B.toInt())
            .setVisibility(
                if (hideOnLock) Notification.VISIBILITY_PRIVATE else Notification.VISIBILITY_PUBLIC,
            )
            .setCategory(Notification.CATEGORY_REMINDER)
            .addAction(Notification.Action.Builder(null, takenAllLabel, takenAllIntent).build())
            .addAction(Notification.Action.Builder(null, snoozeAllLabel, snoozeAllIntent).build())

        if (silent && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setOnlyAlertOnce(true)
        }
        if (hideOnLock) {
            val pubTitle = strMap?.optString("alarmHeader", "")?.takeIf { it.isNotBlank() }
                ?: if (isBn) "ওষুধের রিমাইন্ডার" else "Medicine reminder"
            val pubBody = strMap?.optString("privacySubtitle", "")?.takeIf { it.isNotBlank() }
                ?: if (isBn) "বিস্তারিত দেখতে খুলুন" else "Open to view details"
            val pubBuilder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, channelId)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
            builder.setPublicVersion(
                pubBuilder
                    .setSmallIcon(R.drawable.ic_stat_pill)
                    .setContentTitle(pubTitle)
                    .setContentText(pubBody)
                    .build(),
            )
        }
        if (!silent) {
            val first = items.optJSONObject(0)
            val fsPi = PendingIntent.getActivity(
                context,
                notifId,
                Intent(context, AlarmAlertActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    data = Uri.parse("medr://action/fs_group/$notifId")
                    putExtra(AlarmScheduler.EXTRA_NOTIF_ID, notifId)
                    putExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON, groupJson)
                    putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, snoozeMin)
                    putExtra(AlarmScheduler.EXTRA_STICKY, sticky)
                    if (first != null) {
                        putExtra(AlarmScheduler.EXTRA_MED_ID, first.optString("medicineId", ""))
                    }
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            builder.setFullScreenIntent(fsPi, true)
        }
        nm.notify(notifId, builder.build())
    }

    internal fun postNotification(
        context: Context,
        notifId: Int,
        channelId: String,
        title: String,
        body: String,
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
        silent: Boolean = false,
    ) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val snap = SnapshotStore.readSnapshot(context)
        val isBn = snap?.optString("localeCode", "en") == "bn"
        val hideOnLock = snap?.optBoolean("hideOnLockScreen", false) == true
        val strMap = snap?.optJSONObject("strings")

        val openIntent = PendingIntent.getActivity(
            context,
            notifId,
            Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                data = Uri.parse("medr://open/today/$notifId")
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val takenIntent = PendingIntent.getBroadcast(
            context,
            notifId,
            Intent(context, MedicineActionReceiver::class.java).apply {
                action = AlarmScheduler.ACTION_MARK_TAKEN
                data = Uri.parse("medr://action/taken/$notifId")
                putExtra(AlarmScheduler.EXTRA_NOTIF_ID, notifId)
                putExtra(AlarmScheduler.EXTRA_MED_ID, medId)
                putExtra(AlarmScheduler.EXTRA_DATE_ISO, dateIso)
                putExtra(AlarmScheduler.EXTRA_TIME_ISO, timeIso)
                putExtra(AlarmScheduler.EXTRA_SOURCE, "notification")
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val snoozeIntent = PendingIntent.getBroadcast(
            context,
            notifId,
            Intent(context, MedicineActionReceiver::class.java).apply {
                action = AlarmScheduler.ACTION_SNOOZE
                data = Uri.parse("medr://action/snooze/$notifId")
                putExtra(AlarmScheduler.EXTRA_NOTIF_ID, notifId)
                putExtra(AlarmScheduler.EXTRA_MED_ID, medId)
                putExtra(AlarmScheduler.EXTRA_MED_NAME, medName)
                putExtra(AlarmScheduler.EXTRA_DOSAGE, dosage)
                putExtra(AlarmScheduler.EXTRA_MEAL, meal)
                putExtra(AlarmScheduler.EXTRA_DATE_ISO, dateIso)
                putExtra(AlarmScheduler.EXTRA_TIME_ISO, timeIso)
                putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, snoozeMin)
                putExtra(AlarmScheduler.EXTRA_FULL_SCREEN, fullScreen)
                putExtra(AlarmScheduler.EXTRA_STICKY, sticky)
                putExtra(AlarmScheduler.EXTRA_PHOTO_REL, photoRel)
                putExtra(AlarmScheduler.EXTRA_SOURCE, "notification")
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }

        val takenLabel = strMap?.optString("notifTakenBtn", "")?.takeIf { it.isNotBlank() }
            ?: if (isBn) "খেয়েছি" else "MARK TAKEN"
        val snoozeFmt = strMap?.optString("notifSnoozeFmt", "")?.takeIf { it.isNotBlank() }
        val snoozeLabel = if (snoozeFmt != null) {
            snoozeFmt.replace("{min}", snoozeMin.toString())
        } else {
            if (isBn) "$snoozeMin মি. পরে" else "Snooze ${snoozeMin}m"
        }

        builder
            .setSmallIcon(R.drawable.ic_stat_pill)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(openIntent)
            .setOngoing(sticky)
            .setAutoCancel(!sticky)
            .setColor(0xFF0F213B.toInt())
            .setVisibility(
                if (hideOnLock) Notification.VISIBILITY_PRIVATE else Notification.VISIBILITY_PUBLIC,
            )
            .setCategory(Notification.CATEGORY_REMINDER)
            .addAction(Notification.Action.Builder(null, takenLabel, takenIntent).build())
            .addAction(Notification.Action.Builder(null, snoozeLabel, snoozeIntent).build())

        if (silent && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            builder.setOnlyAlertOnce(true)
        }

        if (hideOnLock) {
            val pubTitle = strMap?.optString("alarmHeader", "")?.takeIf { it.isNotBlank() }
                ?: if (isBn) "ওষুধের রিমাইন্ডার" else "Medicine reminder"
            val pubBody = strMap?.optString("privacySubtitle", "")?.takeIf { it.isNotBlank() }
                ?: if (isBn) "বিস্তারিত দেখতে খুলুন" else "Open to view details"
            val pubBuilder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, channelId)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }
            builder.setPublicVersion(
                pubBuilder
                    .setSmallIcon(R.drawable.ic_stat_pill)
                    .setContentTitle(pubTitle)
                    .setContentText(pubBody)
                    .build(),
            )
        }

        try {
            val largeIcon = AlarmAlertActivity.loadSafeThumbnail(context, photoRel)
                ?: BitmapFactory.decodeResource(context.resources, R.drawable.ic_notif_brand)
            if (largeIcon != null) {
                builder.setLargeIcon(largeIcon)
            }
        } catch (_: Throwable) {
        }

        if (fullScreen && !silent) {
            val fsIntent = PendingIntent.getActivity(
                context,
                notifId,
                Intent(context, AlarmAlertActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                    data = Uri.parse("medr://action/fs/$notifId")
                    putExtra(AlarmScheduler.EXTRA_NOTIF_ID, notifId)
                    putExtra(AlarmScheduler.EXTRA_MED_ID, medId)
                    putExtra(AlarmScheduler.EXTRA_MED_NAME, medName)
                    putExtra(AlarmScheduler.EXTRA_DOSAGE, dosage)
                    putExtra(AlarmScheduler.EXTRA_MEAL, meal)
                    putExtra(AlarmScheduler.EXTRA_DATE_ISO, dateIso)
                    putExtra(AlarmScheduler.EXTRA_TIME_ISO, timeIso)
                    putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, snoozeMin)
                    putExtra(AlarmScheduler.EXTRA_STICKY, sticky)
                    putExtra(AlarmScheduler.EXTRA_PHOTO_REL, photoRel)
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            builder.setFullScreenIntent(fsIntent, true)
        }

        nm.notify(notifId, builder.build())
    }

    private fun handleDoseAction(context: Context, intent: Intent, status: String) {
        val medId = intent.getStringExtra(AlarmScheduler.EXTRA_MED_ID) ?: return
        val dateIso = intent.getStringExtra(AlarmScheduler.EXTRA_DATE_ISO) ?: return
        val timeIso = intent.getStringExtra(AlarmScheduler.EXTRA_TIME_ISO) ?: return
        val source = intent.getStringExtra(AlarmScheduler.EXTRA_SOURCE) ?: "widget"
        val notifId = intent.getIntExtra(AlarmScheduler.EXTRA_NOTIF_ID, -1)

        AlarmSoundService.stop(context)

        val now = System.currentTimeMillis()
        SnapshotStore.recordActionAndPatchSnapshot(
            context = context,
            actionId = UUID.randomUUID().toString(),
            medicineId = medId,
            dateIso = dateIso,
            timeIso = timeIso,
            status = status,
            timestampMs = now,
            snoozeUntilMs = null,
            source = source,
        )

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (notifId > 0) nm.cancel(notifId)
        AlarmScheduler.cancelDoseRelatedAlarmsAndNotifications(context, medId, dateIso, timeIso)
        WidgetRenderer.refreshAll(context)
    }

    private fun handleMarkAllTaken(context: Context, intent: Intent) {
        val items = AlarmGroupingModels.parseItemsSafely(
            intent.getStringExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON),
        )
        if (items.length() == 0) return
        val source = intent.getStringExtra(AlarmScheduler.EXTRA_SOURCE) ?: "alarm"
        val notifId = intent.getIntExtra(AlarmScheduler.EXTRA_NOTIF_ID, GROUP_NOTIF_ID)

        AlarmSoundService.stop(context)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (notifId > 0) nm.cancel(notifId)
        nm.cancel(GROUP_NOTIF_ID)

        val now = System.currentTimeMillis()
        for (i in 0 until items.length()) {
            val item = items.optJSONObject(i) ?: continue
            val medId = item.optString("medicineId", "")
            val dateIso = item.optString("dateIso", "")
            val timeIso = item.optString("timeIso", "")
            if (medId.isEmpty() || dateIso.isEmpty() || timeIso.isEmpty()) continue
            SnapshotStore.recordActionAndPatchSnapshot(
                context = context,
                actionId = UUID.randomUUID().toString(),
                medicineId = medId,
                dateIso = dateIso,
                timeIso = timeIso,
                status = "taken",
                timestampMs = now + i,
                snoozeUntilMs = null,
                source = source,
            )
            AlarmScheduler.cancelDoseRelatedAlarmsAndNotifications(context, medId, dateIso, timeIso)
        }
        WidgetRenderer.refreshAll(context)
    }

    private fun handleSnooze(context: Context, intent: Intent) {
        val medId = intent.getStringExtra(AlarmScheduler.EXTRA_MED_ID) ?: return
        val medName = intent.getStringExtra(AlarmScheduler.EXTRA_MED_NAME) ?: "Medicine"
        val dosage = intent.getStringExtra(AlarmScheduler.EXTRA_DOSAGE) ?: ""
        val meal = intent.getStringExtra(AlarmScheduler.EXTRA_MEAL) ?: ""
        val dateIso = intent.getStringExtra(AlarmScheduler.EXTRA_DATE_ISO) ?: return
        val timeIso = intent.getStringExtra(AlarmScheduler.EXTRA_TIME_ISO) ?: return
        val snoozeMin = intent.getIntExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, 15).coerceIn(5, 120)
        val fullScreen = intent.getBooleanExtra(AlarmScheduler.EXTRA_FULL_SCREEN, false)
        val sticky = intent.getBooleanExtra(AlarmScheduler.EXTRA_STICKY, false)
        val photoRel = intent.getStringExtra(AlarmScheduler.EXTRA_PHOTO_REL) ?: ""
        val source = intent.getStringExtra(AlarmScheduler.EXTRA_SOURCE) ?: "notification"
        val notifId = intent.getIntExtra(AlarmScheduler.EXTRA_NOTIF_ID, -1)

        AlarmSoundService.stop(context)

        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (notifId > 0) nm.cancel(notifId)

        AlarmScheduler.cancelDoseRelatedAlarmsAndNotifications(context, medId, dateIso, timeIso)

        val snoozeId = AlarmScheduler.forDoseId(medId, dateIso, timeIso, "snooze", 0)
        val snoozeUntilMs = AlarmScheduler.scheduleSnoozeAlarm(
            context = context,
            notifId = snoozeId,
            medicineId = medId,
            medicineName = medName,
            dosage = dosage,
            meal = meal,
            dateIso = dateIso,
            timeIso = timeIso,
            snoozeMinutes = snoozeMin,
            fullScreen = fullScreen,
            sticky = sticky,
            photoRel = photoRel,
        )

        SnapshotStore.recordActionAndPatchSnapshot(
            context = context,
            actionId = UUID.randomUUID().toString(),
            medicineId = medId,
            dateIso = dateIso,
            timeIso = timeIso,
            status = "snoozed",
            timestampMs = System.currentTimeMillis(),
            snoozeUntilMs = snoozeUntilMs,
            source = source,
        )
        WidgetRenderer.refreshAll(context)
    }

    private fun handleSnoozeAll(context: Context, intent: Intent) {
        val items = AlarmGroupingModels.parseItemsSafely(
            intent.getStringExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON),
        )
        if (items.length() == 0) return
        val source = intent.getStringExtra(AlarmScheduler.EXTRA_SOURCE) ?: "alarm"
        val notifId = intent.getIntExtra(AlarmScheduler.EXTRA_NOTIF_ID, GROUP_NOTIF_ID)
        val fallbackSnooze = intent.getIntExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, 15).coerceIn(5, 120)
        val shortestSnooze = AlarmGroupingModels.computeShortestSnoozeMinutes(items, fallbackSnooze)
        val triggerMs = System.currentTimeMillis() + shortestSnooze * 60_000L

        AlarmSoundService.stop(context)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (notifId > 0) nm.cancel(notifId)
        nm.cancel(GROUP_NOTIF_ID)

        val now = System.currentTimeMillis()
        for (i in 0 until items.length()) {
            val item = items.optJSONObject(i) ?: continue
            val medId = item.optString("medicineId", "")
            val dateIso = item.optString("dateIso", "")
            val timeIso = item.optString("timeIso", "")
            if (medId.isEmpty() || dateIso.isEmpty() || timeIso.isEmpty()) continue

            AlarmScheduler.cancelDoseRelatedAlarmsAndNotifications(context, medId, dateIso, timeIso)
            val snoozeId = AlarmScheduler.forDoseId(medId, dateIso, timeIso, "snooze", 0)
            AlarmScheduler.scheduleSnoozeAlarm(
                context = context,
                notifId = snoozeId,
                medicineId = medId,
                medicineName = item.optString("medicineName", "Medicine"),
                dosage = item.optString("dosageLabel", ""),
                meal = item.optString("mealLabel", ""),
                dateIso = dateIso,
                timeIso = timeIso,
                snoozeMinutes = shortestSnooze,
                fullScreen = item.optBoolean("useFullScreenAlarm", false),
                sticky = item.optBoolean("isPersistentSticky", false),
                photoRel = item.optString("photoRelPath", ""),
                triggerAtMsOverride = triggerMs,
            )
            SnapshotStore.recordActionAndPatchSnapshot(
                context = context,
                actionId = UUID.randomUUID().toString(),
                medicineId = medId,
                dateIso = dateIso,
                timeIso = timeIso,
                status = "snoozed",
                timestampMs = now + i,
                snoozeUntilMs = triggerMs,
                source = source,
            )
        }
        WidgetRenderer.refreshAll(context)
    }
}
