package com.mondallabs.medicinereminder.alarm

import android.app.Notification
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import com.mondallabs.medicinereminder.R
import com.mondallabs.medicinereminder.data.SnapshotStore
import org.json.JSONArray

/**
 * Plays looping alarm sound on USAGE_ALARM (overrides silent/vibrate) with gentle 90s auto-stop.
 * Uses silent [AlarmScheduler.CHANNEL_ALARM_SERVICE] so notification sound never doubles MediaPlayer.
 * Supports grouped multi-medicine alarms and live merging when overlapping alarms fire.
 */
class AlarmSoundService : Service() {
    private var mediaPlayer: MediaPlayer? = null
    private var vibrator: Vibrator? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var audioManager: AudioManager? = null
    private var audioFocusRequest: AudioFocusRequest? = null
    private var activeItems: JSONArray = JSONArray()
    private val handler = Handler(Looper.getMainLooper())
    private val autoStopRunnable = Runnable { stopSelf() }

    companion object {
        const val ACTION_START = "com.mondallabs.medicinereminder.ALARM_START"
        private const val AUTO_STOP_MS = 90_000L
        private const val FG_NOTIFICATION_ID = 109

        fun start(
            context: Context,
            title: String,
            body: String,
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
            val intent = Intent(context, AlarmSoundService::class.java).apply {
                action = ACTION_START
                putExtra(AlarmScheduler.EXTRA_TITLE, title)
                putExtra(AlarmScheduler.EXTRA_BODY, body)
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
                if (groupItemsJson.isNotBlank()) {
                    putExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON, groupItemsJson)
                }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            try {
                context.stopService(Intent(context, AlarmSoundService::class.java))
            } catch (_: Throwable) {
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        AlarmScheduler.ensureChannels(this)
        val snap = SnapshotStore.readSnapshot(this)
        val isBn = snap?.optString("localeCode", "en") == "bn"
        val strMap = snap?.optJSONObject("strings")
        val hideOnLock = snap?.optBoolean("hideOnLockScreen", false) == true

        val notifId = intent?.getIntExtra(AlarmScheduler.EXTRA_NOTIF_ID, FG_NOTIFICATION_ID) ?: FG_NOTIFICATION_ID
        val medId = intent?.getStringExtra(AlarmScheduler.EXTRA_MED_ID) ?: ""
        val medName = intent?.getStringExtra(AlarmScheduler.EXTRA_MED_NAME) ?: "Medicine"
        val dosage = intent?.getStringExtra(AlarmScheduler.EXTRA_DOSAGE) ?: ""
        val meal = intent?.getStringExtra(AlarmScheduler.EXTRA_MEAL) ?: ""
        val dateIso = intent?.getStringExtra(AlarmScheduler.EXTRA_DATE_ISO) ?: ""
        val timeIso = intent?.getStringExtra(AlarmScheduler.EXTRA_TIME_ISO) ?: ""
        val snoozeMin = (intent?.getIntExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, 15) ?: 15).coerceIn(5, 120)
        val sticky = intent?.getBooleanExtra(AlarmScheduler.EXTRA_STICKY, false) ?: false
        val photoRel = intent?.getStringExtra(AlarmScheduler.EXTRA_PHOTO_REL) ?: ""

        val incomingRaw = intent?.getStringExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON)
        val incomingItems = AlarmGroupingModels.parseItemsSafely(incomingRaw)
        if (incomingItems.length() == 0 && medId.isNotEmpty()) {
            incomingItems.put(
                AlarmGroupingModels.itemToJson(
                    notifId = notifId,
                    role = "primary",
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
                ),
            )
        }
        activeItems = AlarmGroupingModels.mergeItems(activeItems, incomingItems, snap)
        val isGrouped = activeItems.length() >= 2
        val effectiveSnooze = if (activeItems.length() > 0) {
            AlarmGroupingModels.computeShortestSnoozeMinutes(activeItems, snoozeMin)
        } else {
            snoozeMin
        }
        val title = if (isGrouped) {
            AlarmGroupingModels.groupSummaryTitle(activeItems, isBn, strMap)
        } else {
            intent?.getStringExtra(AlarmScheduler.EXTRA_TITLE) ?: "Medicine Alarm"
        }
        val body = if (isGrouped) {
            AlarmGroupingModels.groupSummaryBody(activeItems)
        } else {
            intent?.getStringExtra(AlarmScheduler.EXTRA_BODY) ?: "Time to take your medicine"
        }
        val activeJson = activeItems.toString()

        val fsIntent = Intent(this, AlarmAlertActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra(AlarmScheduler.EXTRA_NOTIF_ID, notifId)
            putExtra(AlarmScheduler.EXTRA_MED_ID, medId)
            putExtra(AlarmScheduler.EXTRA_MED_NAME, medName)
            putExtra(AlarmScheduler.EXTRA_DOSAGE, dosage)
            putExtra(AlarmScheduler.EXTRA_MEAL, meal)
            putExtra(AlarmScheduler.EXTRA_DATE_ISO, dateIso)
            putExtra(AlarmScheduler.EXTRA_TIME_ISO, timeIso)
            putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, effectiveSnooze)
            putExtra(AlarmScheduler.EXTRA_STICKY, sticky)
            putExtra(AlarmScheduler.EXTRA_PHOTO_REL, photoRel)
            putExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON, activeJson)
        }
        val fsPending = PendingIntent.getActivity(
            this,
            FG_NOTIFICATION_ID,
            fsIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, AlarmScheduler.CHANNEL_ALARM_SERVICE)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this).setSound(null).setVibrate(null)
        }

        builder
            .setSmallIcon(R.drawable.ic_stat_pill)
            .setColor(0xFF0F213B.toInt())
            .setContentTitle(title)
            .setContentText(body)
            .setOngoing(true)
            .setAutoCancel(false)
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(
                if (hideOnLock) Notification.VISIBILITY_PRIVATE else Notification.VISIBILITY_PUBLIC,
            )
            .setFullScreenIntent(fsPending, true)
            .setContentIntent(fsPending)

        if (hideOnLock) {
            val pubTitle = strMap?.optString("alarmHeader", "Medicine reminder") ?: "Medicine reminder"
            val pubBuilder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(this, AlarmScheduler.CHANNEL_ALARM_SERVICE)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(this)
            }
            builder.setPublicVersion(
                pubBuilder
                    .setSmallIcon(R.drawable.ic_stat_pill)
                    .setContentTitle(pubTitle)
                    .setContentText(
                        strMap?.optString("privacySubtitle", "Open to view details") ?: "Open to view details",
                    )
                    .build(),
            )
        }

        // Action buttons right on notification 109 so Android 14+ users without FSI permission can still act.
        if (isGrouped) {
            val takenAllLabel = strMap?.optString("notifMarkAllBtn", "")?.takeIf { it.isNotBlank() }
                ?: if (isBn) "সবগুলো খেয়েছি" else "MARK ALL TAKEN"
            val snoozeAllFmt = strMap?.optString("notifSnoozeAllFmt", "")?.takeIf { it.isNotBlank() }
            val snoozeAllLabel = snoozeAllFmt?.replace("{min}", effectiveSnooze.toString())
                ?: if (isBn) "সবগুলো $effectiveSnooze মি. পরে" else "Snooze ALL ${effectiveSnooze}m"

            val takenAllPi = PendingIntent.getBroadcast(
                this,
                FG_NOTIFICATION_ID,
                Intent(this, MedicineActionReceiver::class.java).apply {
                    action = AlarmScheduler.ACTION_MARK_ALL_TAKEN
                    data = Uri.parse("medr://fg/taken_all/$FG_NOTIFICATION_ID")
                    putExtra(AlarmScheduler.EXTRA_NOTIF_ID, notifId)
                    putExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON, activeJson)
                    putExtra(AlarmScheduler.EXTRA_SOURCE, "alarm")
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val snoozeAllPi = PendingIntent.getBroadcast(
                this,
                FG_NOTIFICATION_ID,
                Intent(this, MedicineActionReceiver::class.java).apply {
                    action = AlarmScheduler.ACTION_SNOOZE_ALL
                    data = Uri.parse("medr://fg/snooze_all/$FG_NOTIFICATION_ID")
                    putExtra(AlarmScheduler.EXTRA_NOTIF_ID, notifId)
                    putExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON, activeJson)
                    putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, effectiveSnooze)
                    putExtra(AlarmScheduler.EXTRA_SOURCE, "alarm")
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            builder.addAction(Notification.Action.Builder(null, takenAllLabel, takenAllPi).build())
            builder.addAction(Notification.Action.Builder(null, snoozeAllLabel, snoozeAllPi).build())
        } else if (medId.isNotEmpty()) {
            val takenLabel = strMap?.optString("notifTakenBtn", "")?.takeIf { it.isNotBlank() } ?: "MARK TAKEN"
            val snoozeFmt = strMap?.optString("notifSnoozeFmt", "")?.takeIf { it.isNotBlank() }
            val snoozeLabel = snoozeFmt?.replace("{min}", effectiveSnooze.toString())
                ?: "Snooze ${effectiveSnooze}m"

            val takenPi = PendingIntent.getBroadcast(
                this,
                FG_NOTIFICATION_ID,
                Intent(this, MedicineActionReceiver::class.java).apply {
                    action = AlarmScheduler.ACTION_MARK_TAKEN
                    data = Uri.parse("medr://fg/taken/$notifId")
                    putExtra(AlarmScheduler.EXTRA_NOTIF_ID, notifId)
                    putExtra(AlarmScheduler.EXTRA_MED_ID, medId)
                    putExtra(AlarmScheduler.EXTRA_DATE_ISO, dateIso)
                    putExtra(AlarmScheduler.EXTRA_TIME_ISO, timeIso)
                    putExtra(AlarmScheduler.EXTRA_SOURCE, "alarm")
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            val snoozePi = PendingIntent.getBroadcast(
                this,
                FG_NOTIFICATION_ID,
                Intent(this, MedicineActionReceiver::class.java).apply {
                    action = AlarmScheduler.ACTION_SNOOZE
                    data = Uri.parse("medr://fg/snooze/$notifId")
                    putExtra(AlarmScheduler.EXTRA_NOTIF_ID, notifId)
                    putExtra(AlarmScheduler.EXTRA_MED_ID, medId)
                    putExtra(AlarmScheduler.EXTRA_MED_NAME, medName)
                    putExtra(AlarmScheduler.EXTRA_DOSAGE, dosage)
                    putExtra(AlarmScheduler.EXTRA_MEAL, meal)
                    putExtra(AlarmScheduler.EXTRA_DATE_ISO, dateIso)
                    putExtra(AlarmScheduler.EXTRA_TIME_ISO, timeIso)
                    putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, effectiveSnooze)
                    putExtra(AlarmScheduler.EXTRA_FULL_SCREEN, true)
                    putExtra(AlarmScheduler.EXTRA_STICKY, sticky)
                    putExtra(AlarmScheduler.EXTRA_PHOTO_REL, photoRel)
                    putExtra(AlarmScheduler.EXTRA_SOURCE, "alarm")
                },
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            builder.addAction(Notification.Action.Builder(null, takenLabel, takenPi).build())
            builder.addAction(Notification.Action.Builder(null, snoozeLabel, snoozePi).build())
        }

        val notif = builder.build()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    FG_NOTIFICATION_ID,
                    notif,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
                )
            } else {
                startForeground(FG_NOTIFICATION_ID, notif)
            }
        } catch (_: Throwable) {
            stopSelf()
            return START_NOT_STICKY
        }

        acquireWakeLock()
        requestAudioFocus()
        if (mediaPlayer == null) {
            startRinging()
            startVibrating()
        }

        handler.removeCallbacks(autoStopRunnable)
        handler.postDelayed(autoStopRunnable, AUTO_STOP_MS)
        return START_NOT_STICKY
    }

    private fun acquireWakeLock() {
        releaseWakeLock()
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(
                PowerManager.PARTIAL_WAKE_LOCK,
                "MedicineReminder:AlarmWake",
            ).apply {
                setReferenceCounted(false)
                acquire(AUTO_STOP_MS + 5_000L)
            }
        } catch (_: Throwable) {
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Throwable) {
        }
        wakeLock = null
    }

    private fun requestAudioFocus() {
        try {
            audioManager = getSystemService(Context.AUDIO_SERVICE) as AudioManager
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_ALARM)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                audioFocusRequest = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                    .setAudioAttributes(attrs)
                    .build()
                audioManager?.requestAudioFocus(audioFocusRequest!!)
            } else {
                @Suppress("DEPRECATION")
                audioManager?.requestAudioFocus(null, AudioManager.STREAM_ALARM, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
            }
        } catch (_: Throwable) {
        }
    }

    private fun abandonAudioFocus() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                audioFocusRequest?.let { audioManager?.abandonAudioFocusRequest(it) }
                audioFocusRequest = null
            } else {
                @Suppress("DEPRECATION")
                audioManager?.abandonAudioFocus(null)
            }
        } catch (_: Throwable) {
        }
    }

    private fun startRinging(fallbackStep: Int = 0) {
        stopRinging()
        val uris = listOfNotNull(
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM),
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE),
            RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION),
        )
        val uri = uris.getOrNull(fallbackStep) ?: return
        try {
            mediaPlayer = MediaPlayer().apply {
                setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build(),
                )
                setDataSource(this@AlarmSoundService, uri)
                isLooping = true
                setOnPreparedListener { mp ->
                    try {
                        mp.start()
                    } catch (_: Throwable) {
                    }
                }
                setOnErrorListener { _, _, _ ->
                    if (fallbackStep + 1 < uris.size) {
                        handler.post { startRinging(fallbackStep + 1) }
                    }
                    true
                }
                prepareAsync()
            }
        } catch (_: Throwable) {
            if (fallbackStep + 1 < uris.size) startRinging(fallbackStep + 1)
        }
    }

    private fun startVibrating() {
        try {
            vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                (getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager).defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }
            val pattern = longArrayOf(0, 600, 350, 600, 350)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator?.vibrate(VibrationEffect.createWaveform(pattern, 0))
            } else {
                @Suppress("DEPRECATION")
                vibrator?.vibrate(pattern, 0)
            }
        } catch (_: Throwable) {
        }
    }

    private fun stopRinging() {
        try {
            mediaPlayer?.stop()
        } catch (_: Throwable) {
        }
        try {
            mediaPlayer?.release()
        } catch (_: Throwable) {
        }
        mediaPlayer = null
    }

    override fun onDestroy() {
        handler.removeCallbacks(autoStopRunnable)
        activeItems = JSONArray()
        stopRinging()
        abandonAudioFocus()
        try {
            vibrator?.cancel()
        } catch (_: Throwable) {
        }
        releaseWakeLock()
        super.onDestroy()
    }
}
