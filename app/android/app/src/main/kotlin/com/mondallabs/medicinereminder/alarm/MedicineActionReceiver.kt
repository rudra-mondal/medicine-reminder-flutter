package com.mondallabs.medicinereminder.alarm

import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Build
import com.mondallabs.medicinereminder.MainActivity
import com.mondallabs.medicinereminder.R
import com.mondallabs.medicinereminder.data.ActionLogModels
import com.mondallabs.medicinereminder.data.SnapshotStore
import com.mondallabs.medicinereminder.widgets.WidgetRenderer
import java.util.UUID

/**
 * Single ultra-fast native handler for:
 * - Scheduled alarm / notification / nag firing
 * - Instant `Taken`, `Snooze`, and `Skip` taps from notifications, widgets & alarms
 * - Midnight `00:00:05` rollover widget refresh
 */
class MedicineActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        AlarmScheduler.ensureChannels(context)

        when (action) {
            AlarmScheduler.ACTION_FIRE_ALARM -> handleFire(context, intent)
            AlarmScheduler.ACTION_MARK_TAKEN -> handleDoseAction(context, intent, "taken")
            AlarmScheduler.ACTION_SKIP -> handleDoseAction(context, intent, "skipped")
            AlarmScheduler.ACTION_SNOOZE -> handleSnooze(context, intent)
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

        // Safety gate: never ring or notify if Mom already took or skipped this dose!
        val snap = SnapshotStore.readSnapshot(context)
        if (ActionLogModels.isDoseCompleted(snap, medId, dateIso, timeIso)) {
            return
        }

        val notifId = intent.getIntExtra(AlarmScheduler.EXTRA_NOTIF_ID, 200)
        val role = intent.getStringExtra(AlarmScheduler.EXTRA_ROLE) ?: "primary"
        val medName = intent.getStringExtra(AlarmScheduler.EXTRA_MED_NAME) ?: "Medicine"
        val dosage = intent.getStringExtra(AlarmScheduler.EXTRA_DOSAGE) ?: ""
        val meal = intent.getStringExtra(AlarmScheduler.EXTRA_MEAL) ?: ""
        val title = intent.getStringExtra(AlarmScheduler.EXTRA_TITLE) ?: "Time for $medName"
        val body = intent.getStringExtra(AlarmScheduler.EXTRA_BODY) ?: meal
        val fullScreen = intent.getBooleanExtra(AlarmScheduler.EXTRA_FULL_SCREEN, false)
        val sticky = intent.getBooleanExtra(AlarmScheduler.EXTRA_STICKY, false)
        val snoozeMin = intent.getIntExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, 15).coerceIn(5, 120)
        val photoRel = intent.getStringExtra(AlarmScheduler.EXTRA_PHOTO_REL) ?: ""

        if (fullScreen && role != "nag") {
            val fsIntent = Intent(context, AlarmAlertActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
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
            }
            try {
                AlarmSoundService.start(context, title, body, fsIntent)
                context.startActivity(fsIntent)
            } catch (_: Throwable) {
                // Safe Android 12-16 fallback if background FGS/activity start is restricted.
                postNotification(
                    context, notifId, AlarmScheduler.CHANNEL_ALARM, title, body,
                    medId, medName, dosage, meal, dateIso, timeIso,
                    snoozeMin, fullScreen, sticky, photoRel,
                )
            }
            // Keep a sticky card too if requested.
            if (sticky) {
                postNotification(
                    context, notifId, AlarmScheduler.CHANNEL_STICKY, title, body,
                    medId, medName, dosage, meal, dateIso, timeIso,
                    snoozeMin, fullScreen, true, photoRel,
                )
            }
            return
        }

        val channelId = when {
            role == "nag" -> AlarmScheduler.CHANNEL_NAG
            sticky -> AlarmScheduler.CHANNEL_STICKY
            else -> AlarmScheduler.CHANNEL_STANDARD
        }

        postNotification(
            context, notifId, channelId, title, body,
            medId, medName, dosage, meal, dateIso, timeIso,
            snoozeMin, fullScreen, sticky, photoRel,
        )
    }

    private fun postNotification(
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
    ) {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val openIntent = PendingIntent.getActivity(
            context,
            notifId,
            Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val takenIntent = PendingIntent.getBroadcast(
            context,
            notifId xor 0x1010,
            Intent(context, MedicineActionReceiver::class.java).apply {
                action = AlarmScheduler.ACTION_MARK_TAKEN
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
            notifId xor 0x2020,
            Intent(context, MedicineActionReceiver::class.java).apply {
                action = AlarmScheduler.ACTION_SNOOZE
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

        val strMap = SnapshotStore.readSnapshot(context)?.optJSONObject("strings")
        val takenLabel = strMap?.optString("notifTakenBtn", "MARK TAKEN")?.ifBlank { "MARK TAKEN" } ?: "MARK TAKEN"
        val snoozeFmt = strMap?.optString("notifSnoozeFmt", "")?.ifBlank { "" }
        val snoozeLabel = if (snoozeFmt != null) {
            snoozeFmt.replace("{min}", snoozeMin.toString())
        } else {
            val snoozePrefix = strMap?.optString("notifSnoozePrefix", "Snooze ") ?: "Snooze "
            "${snoozePrefix}${snoozeMin}m"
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
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setCategory(Notification.CATEGORY_REMINDER)
            .addAction(
                Notification.Action.Builder(null, takenLabel, takenIntent).build(),
            )
            .addAction(
                Notification.Action.Builder(null, snoozeLabel, snoozeIntent).build(),
            )

        try {
            val largeIcon = AlarmAlertActivity.loadSafeThumbnail(context, photoRel)
                ?: BitmapFactory.decodeResource(context.resources, R.drawable.ic_notif_brand)
            if (largeIcon != null) {
                builder.setLargeIcon(largeIcon)
            }
        } catch (_: Throwable) {
        }

        if (fullScreen) {
            val fsIntent = PendingIntent.getActivity(
                context,
                notifId xor 0x3030,
                Intent(context, AlarmAlertActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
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

        val snoozeId =
            (("$medId|$dateIso|$timeIso|snooze".hashCode() and 0x7FFFFFFF) % 1_900_000_000) + 10_000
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
}
