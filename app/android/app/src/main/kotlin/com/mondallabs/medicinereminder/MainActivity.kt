package com.mondallabs.medicinereminder

import android.Manifest
import android.app.Notification
import android.app.NotificationManager
import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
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
                    "getAppVersion" -> {
                        val info = readPackageVersion()
                        result.success(info)
                    }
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
                        val filename = call.argument<String>("filename") ?: "export.txt"
                        val content = call.argument<String>("content") ?: ""
                        val mimeType = call.argument<String>("mimeType") ?: "text/plain"
                        val savedName = saveBytesToDocuments(
                            subfolder,
                            filename,
                            content.toByteArray(Charsets.UTF_8),
                            mimeType,
                        )
                        if (savedName != null) {
                            result.success(savedName)
                        } else {
                            result.error("IO_ERROR", "Could not save file to Documents/$subfolder", null)
                        }
                    }
                    "saveDocumentBytes" -> {
                        val subfolder = call.argument<String>("subfolder") ?: "MedicineReminder/backups"
                        val filename = call.argument<String>("filename") ?: "backup_latest.medr"
                        val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                        val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                        val savedName = saveBytesToDocuments(subfolder, filename, bytes, mimeType)
                        if (savedName != null) {
                            result.success(savedName)
                        } else {
                            result.error("IO_ERROR", "Could not save archive to Documents/$subfolder", null)
                        }
                    }
                    "sendTestNotification" -> {
                        sendTestNotification()
                        result.success(true)
                    }
                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                            PackageManager.PERMISSION_GRANTED
                        ) {
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
                        }
                        result.success(true)
                    }
                    "previewFullScreenAlarm" -> {
                        val snap = SnapshotStore.readSnapshot(this)
                        val isBn = snap?.optString("localeCode", "en") == "bn"
                        startActivity(
                            Intent(this, AlarmAlertActivity::class.java).apply {
                                putExtra("is_preview", true)
                                putExtra(
                                    AlarmScheduler.EXTRA_MED_NAME,
                                    if (isBn) "সকালের ভিটামিন" else "Morning Vitamin",
                                )
                                putExtra(
                                    AlarmScheduler.EXTRA_DOSAGE,
                                    if (isBn) "1টা ট্যাবলেট" else "1 tablet",
                                )
                                putExtra(
                                    AlarmScheduler.EXTRA_MEAL,
                                    if (isBn) "সকালের নাস্তার পরে" else "After breakfast",
                                )
                                putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, 15)
                            },
                        )
                        result.success(true)
                    }
                    "checkSystemHealth" -> {
                        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        val fsAllowed = if (Build.VERSION.SDK_INT >= 34) {
                            nm.canUseFullScreenIntent()
                        } else {
                            true
                        }
                        result.success(
                            mapOf(
                                "notificationsEnabled" to nm.areNotificationsEnabled(),
                                "exactAlarmAllowed" to AlarmScheduler.canScheduleExact(this),
                                "batteryUnrestricted" to pm.isIgnoringBatteryOptimizations(packageName),
                                "fullScreenIntentAllowed" to fsAllowed,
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
        val snap = SnapshotStore.readSnapshot(this)
        val isBn = snap?.optString("localeCode", "en") == "bn"
        val title = if (isBn) "Medicine Reminder কাজ করছে!" else "Medicine Reminder is working!"
        val body = if (isBn) {
            "আপনার ফোনে নোটিফিকেশন ঠিকভাবে চালু আছে।"
        } else {
            "Notifications are set up properly on this phone."
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, AlarmScheduler.CHANNEL_STANDARD)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val notifBuilder = builder
            .setSmallIcon(R.drawable.ic_stat_pill)
            .setContentTitle(title)
            .setContentText(body)
            .setAutoCancel(true)
            .setColor(0xFF0F213B.toInt())
        try {
            notifBuilder.setLargeIcon(
                BitmapFactory.decodeResource(resources, R.drawable.ic_notif_brand),
            )
        } catch (_: Throwable) {
        }
        nm.notify(102, notifBuilder.build())
    }

    /**
     * Scoped MediaStore write to `Documents/MedicineReminder/...` requiring zero broad storage permission.
     * Survives app uninstall & reinstall on Android 12!
     */
    private fun saveBytesToDocuments(
        subfolder: String,
        filename: String,
        bytes: ByteArray,
        mimeType: String,
    ): String? {
        val safeName = filename
            .replace(Regex("\\.\\.+"), ".")
            .replace(Regex("[^a-zA-Z0-9._-]"), "_")
            .trimStart('.')
            .ifBlank { "export.medr" }
        val safeSub = subfolder
            .replace("..", "")
            .replace(Regex("[^a-zA-Z0-9/_-]"), "")
            .trim('/')
            .ifBlank { "MedicineReminder" }
        val relativePath = "${Environment.DIRECTORY_DOCUMENTS}/$safeSub/"

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val resolver = contentResolver
                val collection = MediaStore.Files.getContentUri("external")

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
                try {
                    val out = resolver.openOutputStream(uri)
                        ?: throw java.io.IOException("Output stream unavailable")
                    out.use { stream ->
                        stream.write(bytes)
                        stream.flush()
                    }
                    values.clear()
                    values.put(MediaStore.MediaColumns.IS_PENDING, 0)
                    resolver.update(uri, values, null, null)
                    "$relativePath$safeName"
                } catch (_: Throwable) {
                    // Clean up dangling IS_PENDING record so 0-byte ghost files never remain.
                    try {
                        resolver.delete(uri, null, null)
                    } catch (_: Throwable) {
                    }
                    null
                }
            } else {
                val dir = File(
                    Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOCUMENTS),
                    safeSub,
                )
                if (!dir.exists()) dir.mkdirs()
                val out = File(dir, safeName)
                out.writeBytes(bytes)
                out.absolutePath
            }
        } catch (_: Throwable) {
            null
        }
    }

    private fun readPackageVersion(): Map<String, String> {
        return try {
            @Suppress("DEPRECATION")
            val pi = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    packageName,
                    android.content.pm.PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                packageManager.getPackageInfo(packageName, 0)
            }
            val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                pi.longVersionCode.toString()
            } else {
                @Suppress("DEPRECATION")
                pi.versionCode.toString()
            }
            mapOf(
                "versionName" to (pi.versionName ?: "1.0.0"),
                "buildNumber" to code,
            )
        } catch (_: Throwable) {
            mapOf("versionName" to "1.0.0", "buildNumber" to "1")
        }
    }

    private fun openTargetSetting(target: String): Boolean {
        val mfr = Build.MANUFACTURER.lowercase()
        val intents = when (target) {
            "notifications" -> listOf(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                    putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                },
            )
            "full_screen_intent" -> if (Build.VERSION.SDK_INT >= 34) {
                listOf(
                    Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT).apply {
                        data = Uri.parse("package:$packageName")
                    },
                    appDetailsIntent(),
                )
            } else {
                listOf(appDetailsIntent())
            }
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
            "autostart" -> when {
                mfr.contains("xiaomi") || mfr.contains("redmi") || mfr.contains("poco") -> listOf(
                    Intent().setComponent(
                        ComponentName(
                            "com.miui.securitycenter",
                            "com.miui.permcenter.autostart.AutoStartManagementActivity",
                        ),
                    ),
                    appDetailsIntent(),
                )
                mfr.contains("oppo") || mfr.contains("realme") || mfr.contains("oneplus") -> listOf(
                    Intent().setComponent(
                        ComponentName(
                            "com.coloros.safecenter",
                            "com.coloros.safecenter.startupapp.StartupAppListActivity",
                        ),
                    ),
                    Intent().setComponent(
                        ComponentName(
                            "com.oplus.battery",
                            "com.oplus.powermanager.fuelgaue.PowerUsageModelActivity",
                        ),
                    ),
                    appDetailsIntent(),
                )
                mfr.contains("vivo") || mfr.contains("iqoo") -> listOf(
                    Intent().setComponent(
                        ComponentName(
                            "com.iqoo.secure",
                            "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager",
                        ),
                    ),
                    Intent().setComponent(
                        ComponentName(
                            "com.vivo.permissionmanager",
                            "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
                        ),
                    ),
                    appDetailsIntent(),
                )
                mfr.contains("samsung") -> listOf(
                    Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
                    appDetailsIntent(),
                )
                else -> listOf(
                    // Tecno / Infinix / Itel (Transsion Phone Master)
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
            }
            "power_marathon" -> when {
                mfr.contains("xiaomi") || mfr.contains("redmi") || mfr.contains("poco") -> listOf(
                    Intent().setComponent(
                        ComponentName(
                            "com.miui.powerkeeper",
                            "com.miui.powerkeeper.ui.HiddenAppsConfigActivity",
                        ),
                    ),
                    appDetailsIntent(),
                )
                mfr.contains("samsung") -> listOf(
                    Intent().setComponent(
                        ComponentName(
                            "com.samsung.android.lool",
                            "com.samsung.android.sm.battery.ui.BatteryActivity",
                        ),
                    ),
                    Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
                )
                else -> listOf(
                    Intent().setComponent(
                        ComponentName(
                            "com.transsion.power",
                            "com.transsion.power.PowerMainActivity",
                        ),
                    ),
                    Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
                )
            }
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
