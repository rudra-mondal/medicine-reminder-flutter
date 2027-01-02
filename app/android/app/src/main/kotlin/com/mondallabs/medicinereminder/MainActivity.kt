package com.mondallabs.medicinereminder

import android.Manifest
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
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
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "com.mondallabs.medicinereminder/native"
    private val ioExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var pendingPermResult: MethodChannel.Result? = null
    private var pendingInitialTab: String? = null
    private var methodChannel: MethodChannel? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val tab = intent.getStringExtra("open_tab")
        if (!tab.isNullOrBlank()) {
            pendingInitialTab = tab
            methodChannel?.invokeMethod("openTab", tab)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 1001) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermResult?.success(granted)
            pendingPermResult = null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        AlarmScheduler.ensureChannels(this)
        intent?.getStringExtra("open_tab")?.takeIf { it.isNotBlank() }?.let {
            pendingInitialTab = it
        }

        val ch = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel = ch
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "getAppVersion" -> result.success(readPackageVersion())
                "consumeInitialTab" -> {
                    val tab = pendingInitialTab
                    pendingInitialTab = null
                    result.success(tab)
                }
                "syncAlarms" -> {
                    val json = call.argument<String>("alarmsJson") ?: "[]"
                    val midnightMs = call.argument<Long>("midnightAtMs")
                        ?: AlarmScheduler.computeNextMidnightMs()
                    val appCtx = applicationContext
                    ioExecutor.execute {
                        AlarmScheduler.syncPlan(appCtx, json, midnightMs)
                        mainHandler.post { result.success(true) }
                    }
                }
                "cancelDoseAlarms" -> {
                    val medId = call.argument<String>("medicineId") ?: ""
                    val dateIso = call.argument<String>("dateIso") ?: ""
                    val timeIso = call.argument<String>("timeIso") ?: ""
                    val ids = call.argument<List<Int>>("ids") ?: emptyList()
                    val appCtx = applicationContext
                    ioExecutor.execute {
                        AlarmScheduler.cancelDoseRelatedAlarmsAndNotifications(
                            appCtx, medId, dateIso, timeIso,
                        )
                        AlarmScheduler.cancelIds(appCtx, ids)
                        mainHandler.post { result.success(true) }
                    }
                }
                "cancelMedicineAlarms" -> {
                    val medId = call.argument<String>("medicineId") ?: ""
                    val appCtx = applicationContext
                    ioExecutor.execute {
                        if (medId.isNotEmpty()) AlarmScheduler.cancelMedicineAlarms(appCtx, medId)
                        mainHandler.post { result.success(true) }
                    }
                }
                "refreshWidgets" -> {
                    val snapJson = call.argument<String>("snapshotJson")
                    val appCtx = applicationContext
                    ioExecutor.execute {
                        if (!snapJson.isNullOrBlank()) {
                            SnapshotStore.writeSnapshotRaw(appCtx, snapJson)
                            AlarmScheduler.ensureChannels(appCtx)
                        }
                        WidgetRenderer.refreshAll(appCtx)
                        mainHandler.post { result.success(true) }
                    }
                }
                "getPendingNativeActions" -> {
                    val appCtx = applicationContext
                    ioExecutor.execute {
                        val raw = SnapshotStore.readPendingActionsRaw(appCtx)
                        mainHandler.post { result.success(raw) }
                    }
                }
                "ackPendingNativeActions" -> {
                    val ids = call.argument<List<String>>("actionIds") ?: emptyList()
                    val appCtx = applicationContext
                    ioExecutor.execute {
                        SnapshotStore.ackPendingActions(appCtx, ids.toSet())
                        mainHandler.post { result.success(true) }
                    }
                }
                "clearPendingNativeActions" -> {
                    val appCtx = applicationContext
                    ioExecutor.execute {
                        SnapshotStore.clearPendingActions(appCtx)
                        mainHandler.post { result.success(true) }
                    }
                }
                "saveDocumentFile" -> {
                    val subfolder = call.argument<String>("subfolder") ?: "MedicineReminder"
                    val filename = call.argument<String>("filename") ?: "export.txt"
                    val content = call.argument<String>("content") ?: ""
                    val mimeType = call.argument<String>("mimeType") ?: "text/plain"
                    val bytes = content.toByteArray(Charsets.UTF_8)
                    ioExecutor.execute {
                        val savedName = saveBytesToDocuments(subfolder, filename, bytes, mimeType)
                        mainHandler.post {
                            if (savedName != null) {
                                result.success(savedName)
                            } else {
                                result.error("IO_ERROR", "Could not save file to Documents/$subfolder", null)
                            }
                        }
                    }
                }
                "saveDocumentBytes" -> {
                    val subfolder = call.argument<String>("subfolder") ?: "MedicineReminder/backups"
                    val filename = call.argument<String>("filename") ?: "backup_latest.medr"
                    val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                    val mimeType = call.argument<String>("mimeType") ?: "application/octet-stream"
                    ioExecutor.execute {
                        val savedName = saveBytesToDocuments(subfolder, filename, bytes, mimeType)
                        mainHandler.post {
                            if (savedName != null) {
                                result.success(savedName)
                            } else {
                                result.error("IO_ERROR", "Could not save archive to Documents/$subfolder", null)
                            }
                        }
                    }
                }
                "sendTestNotification" -> {
                    val ok = sendTestNotification()
                    result.success(ok)
                }
                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                        PackageManager.PERMISSION_GRANTED
                    ) {
                        pendingPermResult?.success(false)
                        pendingPermResult = result
                        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 1001)
                    } else {
                        result.success(true)
                    }
                }
                "previewFullScreenAlarm" -> {
                    val defaultSnooze = (call.argument<Int>("snoozeMinutes") ?: 15).coerceIn(5, 120)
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
                            putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, defaultSnooze)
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
                    result.success(openTargetSetting(target))
                }
                "openExternalUrl" -> {
                    val rawUrl = call.argument<String>("url") ?: ""
                    val ok = try {
                        val uri = Uri.parse(rawUrl)
                        if (uri.scheme?.lowercase() == "https" && !uri.host.isNullOrBlank()) {
                            startActivity(Intent(Intent.ACTION_VIEW, uri))
                            true
                        } else {
                            false
                        }
                    } catch (_: Throwable) {
                        false
                    }
                    result.success(ok)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        pendingPermResult = null
        ioExecutor.shutdown()
        super.onDestroy()
    }

    private fun sendTestNotification(): Boolean {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (!nm.areNotificationsEnabled()) return false
        val snap = SnapshotStore.readSnapshot(this)
        val isBn = snap?.optString("localeCode", "en") == "bn"
        val title = if (isBn) "Medicine Reminder কাজ করছে!" else "Medicine Reminder is working!"
        val body = if (isBn) {
            "আপনার ফোনে নোটিফিকেশন ঠিকভাবে চালু আছে।"
        } else {
            "Notifications are set up properly on this phone."
        }
        val openPi = PendingIntent.getActivity(
            this,
            102,
            Intent(this, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            },
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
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
            .setContentIntent(openPi)
            .setAutoCancel(true)
            .setColor(0xFF0F213B.toInt())
        try {
            notifBuilder.setLargeIcon(
                BitmapFactory.decodeResource(resources, R.drawable.ic_notif_brand),
            )
        } catch (_: Throwable) {
        }
        nm.notify(102, notifBuilder.build())
        return true
    }

    /**
     * Scoped MediaStore write to `Documents/MedicineReminder/...` requiring zero broad storage
     * permission on API 29+. Writes new entry BEFORE removing previous entry so a disk-full
     * failure never destroys the prior good backup.
     */
    private fun saveBytesToDocuments(
        subfolder: String,
        filename: String,
        bytes: ByteArray,
        mimeType: String,
    ): String? {
        val safeName = filename
            .replace(Regex("[^a-zA-Z0-9._-]"), "_")
            .replace(Regex("\\.\\.+"), ".")
            .trimStart('.')
            .ifBlank { "export.medr" }
        val safeSub = subfolder
            .replace(Regex("[^a-zA-Z0-9/_-]"), "")
            .split("/")
            .filter { it.isNotBlank() && it != "." && it != ".." }
            .joinToString("/")
            .ifBlank { "MedicineReminder" }
        val relativePath = "${Environment.DIRECTORY_DOCUMENTS}/$safeSub/"

        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val resolver = contentResolver
                val collection = MediaStore.Files.getContentUri("external")

                // Remember any prior URI to delete ONLY AFTER the new file commits cleanly.
                val priorUris = mutableListOf<Uri>()
                val selection = "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND ${MediaStore.MediaColumns.RELATIVE_PATH} = ?"
                val args = arrayOf(safeName, relativePath)
                try {
                    resolver.query(
                        collection,
                        arrayOf(MediaStore.MediaColumns._ID),
                        selection,
                        args,
                        null,
                    )?.use { cursor ->
                        while (cursor.moveToNext()) {
                            val id = cursor.getLong(0)
                            priorUris.add(Uri.withAppendedPath(collection, id.toString()))
                        }
                    }
                } catch (_: Throwable) {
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
                    // Delete old duplicate(s) only after the new archive is safely committed.
                    for (oldUri in priorUris) {
                        if (oldUri != uri) {
                            try {
                                resolver.delete(oldUri, null, null)
                            } catch (_: SecurityException) {
                            }
                        }
                    }
                    "$relativePath$safeName"
                } catch (_: Throwable) {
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
                val tmp = File(dir, "$safeName.tmp")
                tmp.writeBytes(bytes)
                if (!tmp.renameTo(out)) {
                    tmp.copyTo(out, overwrite = true)
                    tmp.delete()
                }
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
                    PackageManager.PackageInfoFlags.of(0),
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
                            "com.oplus.safecenter",
                            "com.oplus.safecenter.startupapp.StartupAppListActivity",
                        ),
                    ),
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
            }
        }
        return false
    }

    private fun appDetailsIntent() = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
        data = Uri.parse("package:$packageName")
    }
}
