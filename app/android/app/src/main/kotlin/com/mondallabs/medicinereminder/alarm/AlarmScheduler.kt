package com.mondallabs.medicinereminder.alarm

import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import com.mondallabs.medicinereminder.MainActivity
import com.mondallabs.medicinereminder.data.SnapshotStore
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar

object AlarmScheduler {
    const val CHANNEL_STANDARD = "med_standard"
    const val CHANNEL_STICKY = "med_sticky"
    const val CHANNEL_ALARM = "med_alarm"
    const val CHANNEL_NAG = "med_nag"

    const val ACTION_FIRE_ALARM = "com.mondallabs.medicinereminder.ACTION_FIRE_ALARM"
    const val ACTION_MARK_TAKEN = "com.mondallabs.medicinereminder.ACTION_MARK_TAKEN"
    const val ACTION_SNOOZE = "com.mondallabs.medicinereminder.ACTION_SNOOZE"
    const val ACTION_SKIP = "com.mondallabs.medicinereminder.ACTION_SKIP"
    const val ACTION_MIDNIGHT = "com.mondallabs.medicinereminder.ACTION_MIDNIGHT_ROLLOVER"

    const val MIDNIGHT_REQUEST_CODE = 101

    const val EXTRA_NOTIF_ID = "notif_id"
    const val EXTRA_ROLE = "role"
    const val EXTRA_MED_ID = "med_id"
    const val EXTRA_MED_NAME = "med_name"
    const val EXTRA_DOSAGE = "dosage"
    const val EXTRA_MEAL = "meal"
    const val EXTRA_DATE_ISO = "date_iso"
    const val EXTRA_TIME_ISO = "time_iso"
    const val EXTRA_TITLE = "title"
    const val EXTRA_BODY = "body"
    const val EXTRA_FULL_SCREEN = "full_screen"
    const val EXTRA_STICKY = "sticky"
    const val EXTRA_SNOOZE_MIN = "snooze_min"
    const val EXTRA_PHOTO_REL = "photo_rel"
    const val EXTRA_SOURCE = "source"
    const val EXTRA_TRIGGER_MS = "trigger_ms"
    const val EXTRA_COLOR_HEX = "color_hex"

    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val stdChannel = NotificationChannel(
            CHANNEL_STANDARD,
            "Medicine Reminders",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Scheduled dose reminders respecting phone ring volume."
            enableVibration(true)
            setShowBadge(true)
        }

        val stickyChannel = NotificationChannel(
            CHANNEL_STICKY,
            "Persistent Reminders",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Stays visible until you mark the medicine taken."
            enableVibration(true)
            setShowBadge(true)
        }

        val alarmSound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        val alarmChannel = NotificationChannel(
            CHANNEL_ALARM,
            "Full-Screen Alarms",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Loud alarm alerts that wake the screen for important doses."
            enableVibration(true)
            vibrationPattern = longArrayOf(0, 600, 300, 600, 300, 600)
            setBypassDnd(true)
            lockscreenVisibility = android.app.Notification.VISIBILITY_PUBLIC
            setSound(
                alarmSound,
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build(),
            )
        }

        val nagChannel = NotificationChannel(
            CHANNEL_NAG,
            "Follow-Up Reminders",
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = "Gentle repeat reminders if a dose is not yet marked taken."
            enableVibration(true)
            setShowBadge(true)
        }

        nm.createNotificationChannel(stdChannel)
        nm.createNotificationChannel(stickyChannel)
        nm.createNotificationChannel(alarmChannel)
        nm.createNotificationChannel(nagChannel)
    }

    fun canScheduleExact(context: Context): Boolean {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            am.canScheduleExactAlarms()
        } else {
            true
        }
    }

    /**
     * Replaces all previously scheduled alarms cleanly with the new rolling horizon plan.
     */
    fun syncPlan(context: Context, alarmsJson: String, midnightAtMs: Long) {
        ensureChannels(context)
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

        // Cancel old planned IDs first to avoid orphan ghost alarms.
        val oldIds = SnapshotStore.readActiveNotifIds(context)
        for (i in 0 until oldIds.length()) {
            val id = oldIds.optInt(i, -1)
            if (id > 0) cancelAlarmById(context, am, id)
        }

        val nextIds = JSONArray()
        val parsed = try {
            JSONArray(alarmsJson)
        } catch (_: Throwable) {
            JSONArray()
        }

        val now = System.currentTimeMillis()
        for (i in 0 until parsed.length()) {
            val item = parsed.optJSONObject(i) ?: continue
            val triggerMs = item.optLong("triggerAtMs", 0L)
            val id = item.optInt("id", -1)
            if (id <= 0 || triggerMs <= now) continue

            scheduleSingleItem(context, am, item)
            nextIds.put(id)
        }

        SnapshotStore.saveActiveNotifIds(context, nextIds.toString())
        SnapshotStore.savePlannedAlarms(context, alarmsJson, midnightAtMs)
        scheduleMidnightRollover(context, am, midnightAtMs)
    }

    /** Re-arms upcoming persisted alarms after device reboot / clock change / upgrade. */
    fun rescheduleFromStore(context: Context) {
        val alarms = SnapshotStore.readPlannedAlarms(context)
        val midnight = computeNextMidnightMs()
        syncPlan(context, alarms.toString(), midnight)
    }

    fun scheduleSingleItem(context: Context, am: AlarmManager, item: JSONObject) {
        val id = item.optInt("id", -1)
        val triggerMs = item.optLong("triggerAtMs", 0L)
        if (id <= 0 || triggerMs <= System.currentTimeMillis()) return

        val intent = Intent(context, MedicineActionReceiver::class.java).apply {
            action = ACTION_FIRE_ALARM
            putExtra(EXTRA_NOTIF_ID, id)
            putExtra(EXTRA_ROLE, item.optString("role", "primary"))
            putExtra(EXTRA_MED_ID, item.optString("medicineId", ""))
            putExtra(EXTRA_MED_NAME, item.optString("medicineName", "Medicine"))
            putExtra(EXTRA_DOSAGE, item.optString("dosageLabel", ""))
            putExtra(EXTRA_MEAL, item.optString("mealLabel", ""))
            putExtra(EXTRA_DATE_ISO, item.optString("dateIso", ""))
            putExtra(EXTRA_TIME_ISO, item.optString("timeIso", ""))
            putExtra(EXTRA_TITLE, item.optString("title", "Time for your medicine"))
            putExtra(EXTRA_BODY, item.optString("body", ""))
            putExtra(EXTRA_FULL_SCREEN, item.optBoolean("useFullScreenAlarm", false))
            putExtra(EXTRA_STICKY, item.optBoolean("isPersistentSticky", false))
            putExtra(EXTRA_SNOOZE_MIN, item.optInt("snoozeMinutes", 15).coerceIn(5, 120))
            putExtra(EXTRA_PHOTO_REL, item.optString("photoRelPath", ""))
            putExtra(EXTRA_COLOR_HEX, item.optInt("colorHex", 0xFF0D7C72.toInt()))
        }

        val pi = PendingIntent.getBroadcast(
            context,
            id,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val useAlarmClock = item.optBoolean("useFullScreenAlarm", false)
        setExactSafely(context, am, triggerMs, pi, preferAlarmClock = useAlarmClock)
    }

    fun scheduleSnoozeAlarm(
        context: Context,
        notifId: Int,
        medicineId: String,
        medicineName: String,
        dosage: String,
        meal: String,
        dateIso: String,
        timeIso: String,
        snoozeMinutes: Int,
        fullScreen: Boolean,
        sticky: Boolean,
        photoRel: String,
    ): Long {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val clampedMin = snoozeMinutes.coerceIn(5, 120)
        val triggerMs = System.currentTimeMillis() + clampedMin * 60_000L

        val snoozeTitleFmt = SnapshotStore.readSnapshot(context)
            ?.optJSONObject("strings")
            ?.optString("snoozedTitleFmt", "")
            ?.takeIf { it.isNotBlank() }
        val snoozeTitle = snoozeTitleFmt?.replace("{name}", medicineName)
            ?: "Snoozed: $medicineName"

        val obj = JSONObject()
            .put("id", notifId)
            .put("role", "snooze")
            .put("medicineId", medicineId)
            .put("medicineName", medicineName)
            .put("dosageLabel", dosage)
            .put("mealLabel", meal)
            .put("dateIso", dateIso)
            .put("timeIso", timeIso)
            .put("title", snoozeTitle)
            .put("body", listOf(dosage, meal).filter { it.isNotBlank() }.joinToString(" • "))
            .put("useFullScreenAlarm", fullScreen)
            .put("isPersistentSticky", sticky)
            .put("snoozeMinutes", clampedMin)
            .put("photoRelPath", photoRel)
            .put("triggerAtMs", triggerMs)
        scheduleSingleItem(context, am, obj)
        return triggerMs
    }

    fun cancelDoseRelatedAlarmsAndNotifications(
        context: Context,
        medicineId: String,
        dateIso: String,
        timeIso: String,
    ) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val planned = SnapshotStore.readPlannedAlarms(context)
        for (i in 0 until planned.length()) {
            val item = planned.optJSONObject(i) ?: continue
            if (item.optString("medicineId") == medicineId &&
                item.optString("dateIso") == dateIso &&
                item.optString("timeIso") == timeIso
            ) {
                val id = item.optInt("id", -1)
                if (id > 0) {
                    cancelAlarmById(context, am, id)
                    nm.cancel(id)
                }
            }
        }
        // Also clear any snooze IDs generated deterministically for this dose.
        val snoozeKeyId = (("$medicineId|$dateIso|$timeIso|snooze".hashCode() and 0x7FFFFFFF) % 1_900_000_000) + 10_000
        cancelAlarmById(context, am, snoozeKeyId)
        nm.cancel(snoozeKeyId)
    }

    fun cancelIds(context: Context, ids: List<Int>) {
        val am = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        for (id in ids) {
            if (id > 0) {
                cancelAlarmById(context, am, id)
                nm.cancel(id)
            }
        }
    }

    fun scheduleMidnightRollover(context: Context, am: AlarmManager? = null, targetMs: Long = 0L) {
        val manager = am ?: (context.getSystemService(Context.ALARM_SERVICE) as AlarmManager)
        val whenMs = if (targetMs > System.currentTimeMillis()) targetMs else computeNextMidnightMs()
        val intent = Intent(context, MedicineActionReceiver::class.java).apply {
            action = ACTION_MIDNIGHT
        }
        val pi = PendingIntent.getBroadcast(
            context,
            MIDNIGHT_REQUEST_CODE,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        setExactSafely(context, manager, whenMs, pi, preferAlarmClock = false)
    }

    fun computeNextMidnightMs(): Long {
        val cal = Calendar.getInstance().apply {
            add(Calendar.DAY_OF_YEAR, 1)
            set(Calendar.HOUR_OF_DAY, 0)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 5)
            set(Calendar.MILLISECOND, 0)
        }
        return cal.timeInMillis
    }

    private fun cancelAlarmById(context: Context, am: AlarmManager, id: Int) {
        val intent = Intent(context, MedicineActionReceiver::class.java).apply {
            action = ACTION_FIRE_ALARM
        }
        val pi = PendingIntent.getBroadcast(
            context,
            id,
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (pi != null) {
            am.cancel(pi)
            pi.cancel()
        }
    }

    private fun setExactSafely(
        context: Context,
        am: AlarmManager,
        triggerMs: Long,
        operation: PendingIntent,
        preferAlarmClock: Boolean,
    ) {
        val exactAllowed = canScheduleExact(context)
        try {
            if (preferAlarmClock && exactAllowed) {
                val showIntent = PendingIntent.getActivity(
                    context,
                    0,
                    Intent(context, MainActivity::class.java),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
                am.setAlarmClock(AlarmManager.AlarmClockInfo(triggerMs, showIntent), operation)
                return
            }
            if (exactAllowed) {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMs, operation)
            } else {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMs, operation)
            }
        } catch (_: SecurityException) {
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerMs, operation)
        }
    }
}
