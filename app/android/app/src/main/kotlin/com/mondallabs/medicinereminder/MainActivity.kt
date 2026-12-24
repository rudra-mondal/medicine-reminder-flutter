package com.mondallabs.medicinereminder

import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.PowerManager
import android.provider.MediaStore
import android.provider.Settings
import com.mondallabs.medicinereminder.alarm.AlarmAlertActivity
import com.mondallabs.medicinereminder.alarm.AlarmScheduler
import com.mondallabs.medicinereminder.data.SnapshotStore
import com.mondallabs.medicinereminder.widgets.WidgetRenderer
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.mondallabs.medicinereminder/native"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AlarmScheduler.ensureChannels(this)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "syncAlarms" -> {
                        val json = call.argument<String>("alarmsJson") ?: "[]"
                        val midnightMs = call.argument<Long>("midnightAtMs")
                            ?: AlarmScheduler.computeNextMidnightMs()
                        AlarmScheduler.syncPlan(this, json, midnightMs)
                        result.success(true)
                    }
                    "cancelDoseAlarms" -> {
                        val medId = call.argument<String>("medicineId") ?: ""
                        val dateIso = call.argument<String>("dateIso") ?: ""
                        val timeIso = call.argument<String>("timeIso") ?: ""
                        val ids = call.argument<List<Int>>("ids") ?: emptyList()
                        AlarmScheduler.cancelDoseRelatedAlarmsAndNotifications(
                            this, medId, dateIso, timeIso,
                        )
                        AlarmScheduler.cancelIds(this, ids)
                        result.success(true)
                    }
                    "refreshWidgets" -> {
                        val snapJson = call.argument<String>("snapshotJson")
                        if (!snapJson.isNullOrBlank()) {
                            SnapshotStore.writeSnapshotRaw(this, snapJson)
                        }
                        WidgetRenderer.refreshAll(this)
                        result.success(true)
                    }
                    "getPendingNativeActions" -> {
                        result.success(SnapshotStore.readPendingActionsRaw(this))
                    }
                    "ackPendingNativeActions" -> {
                        val ids = call.argument<List<String>>("actionIds") ?: emptyList()
                        SnapshotStore.ackPendingActions(this, ids.toSet())
                        result.success(true)
                    }
                    "saveDocumentFile" -> {
                        val subfolder = call.argument<String>("subfolder") ?: "MedicineReminder"
                        val filename = call.argument<String>("filename") ?: "backup.json"
                        val content = call.argument<String>("content") ?: ""
                        val mimeType = call.argument<String>("mimeType") ?: "application/json"
                        val savedName = saveToDocuments(subfolder, filename, content, mimeType)
                        if (savedName != null) {
                            result.success(savedName)
                        } else {
                            result.error("IO_ERROR", "Could not save file to Documents/$subfolder", null)
                        }
                    }
                    "sendTestNotification" -> {
                        sendTestNotification()
                        result.success(true)
                    }
                    "previewFullScreenAlarm" -> {
                        startActivity(
                            Intent(this, AlarmAlertActivity::class.java).apply {
                                putExtra("is_preview", true)
                                putExtra(AlarmScheduler.EXTRA_MED_NAME, "Morning Vitamin")
                                putExtra(AlarmScheduler.EXTRA_DOSAGE, "1 tablet")
                                putExtra(AlarmScheduler.EXTRA_MEAL, "After breakfast")
                                putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, 15)
                            },
                        )
                        result.success(true)
                    }
                    "checkSystemHealth" -> {
                        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(
                            mapOf(
                                "notificationsEnabled" to nm.areNotificationsEnabled(),
                                "exactAlarmAllowed" to AlarmScheduler.canScheduleExact(this),
                                "batteryUnrestricted" to pm.isIgnoringBatteryOptimizations(packageName),
                                "manufacturer" to Build.MANUFACTURER,
                                "model" to Build.MODEL,
                                "sdkInt" to Build.VERSION.SDK_INT,
                            ),
                        )
                    }
                    "openSystemSetting" -> {
                        val target = call.argument<String>("target") ?: "app"
                        val opened = openTargetSetting(target)
                        result.success(opened)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun sendTestNotification() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, AlarmScheduler.CHANNEL_STANDARD)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notif = builder
            .setSmallIcon(R.drawable.ic_stat_pill)
            .setContentTitle("Medicine Reminder is working!")
            .setContentText("Notifications are set up properly on this phone.")
            .setAutoCancel(true)
            .setColor(0xFF0D7C72.toInt())
            .build()
        nm.notify(102, notif)
    }

    /**
     * Scoped MediaStore write to `Documents/MedicineReminder/...` requiring zero broad storage permission.
     * Survives app uninstall & reinstall on Android 12!
     */
    private fun saveToDocuments(
        subfolder: String,
        filename: String,
        content: String,
        mimeType: String,
    ): String? {
        val safeName = filename.replace(Regex("[^a-zA-Z0-9._-]"), "_")
        val safeSub = subfolder.replace(Regex("[^a-zA-Z0-9/_-]"), "").trim('/')
        val relativePath = "${Environment.DIRECTORY_DOCUMENTS}/$safeSub/"

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val resolver = contentResolver
                val collection = MediaStore.Files.getContentUri("external")

                // Try replacing our own previously created file with the same name first.
                val selection = "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND ${MediaStore.MediaColumns.RELATIVE_PATH} = ?"
                val args = arrayOf(safeName, relativePath)
                try {
                    resolver.delete(collection, selection, args)
                } catch (_: SecurityException) {
                    // File owned by a previous uninstall UID -> MediaStore safely assigns a unique name.
                }

                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, safeName)
                    put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
                    put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val uri = resolver.insert(collection, values) ?: return null
                resolver.openOutputStream(uri)?.use { stream ->
                    stream.write(content.toByteArray(Charsets.UTF_8))
                    stream.flush()
                }
                values.clear()
                values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                resolver.update(uri, values, null, null)
                "$relativePath$safeName"
            } else {
                val dir = File(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS),
                    safeSub,
                )
                if (!dir.exists()) dir.mkdirs()
                val out = File(dir, safeName)
                out.writeText(content, Charsets.UTF_8)
                out.absolutePath
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun openTargetSetting(target: String): Boolean {
        val intents = when (target) {
            "notifications" -> listOf(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                },
            )
            "exact_alarm" -> if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                listOf(
                    Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                        data = Uri.parse("package:$packageName")
                    },
                )
            } else {
                listOf(appDetailsIntent())
            }
            "battery" -> listOf(
                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                    data = Uri.parse("package:$packageName")
                },
                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
            )
            "autostart" -> listOf(
                // Tecno / Infinix / Transsion Phone Master Auto-start candidates
                Intent().setComponent(
                    ComponentName(
                        "com.transsion.phonemaster",
                        "com.cyin.himgr.autostart.AutoStartActivity",
                    ),
                ),
                Intent().setComponent(
                    ComponentName(
                        "com.transsion.phonemaster",
                        "com.transsion.phonemaster.module.autostart.AutoStartActivity",
                    ),
                ),
                Intent().setComponent(
                    ComponentName(
                        "com.transsion.power",
                        "com.transsion.power.PowerMainActivity",
                    ),
                ),
                packageManager.getLaunchIntentForPackage("com.transsion.phonemaster")
                    ?: appDetailsIntent(),
            )
            "power_marathon" -> listOf(
                Intent().setComponent(
                    ComponentName(
                        "com.transsion.power",
                        "com.transsion.power.PowerMainActivity",
                    ),
                ),
                Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
            )
            else -> listOf(appDetailsIntent())
        }

        for (candidate in intents) {
            try {
                candidate.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                startActivity(candidate)
                return true
            } catch (_: Throwable) {
                // Try next fallback cleanly.
            }
        }
        return false
    }

    private fun appDetailsIntent() = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
        data = Uri.parse("package:$packageName")
    }
}
