package com.mondallabs.medicinereminder.alarm

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Bundle
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.ImageView
import android.widget.TextView
import com.mondallabs.medicinereminder.R
import java.io.File

/**
 * Lightweight native full-screen lock-screen wake alarm UI.
 * Launches instantaneously on 2 GB RAM with zero Flutter engine cold-start overhead.
 */
class AlarmAlertActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
            val km = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
            km.requestDismissKeyguard(this, null)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD,
            )
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        setContentView(R.layout.alarm_alert_activity)

        val isPreview = intent.getBooleanExtra("is_preview", false)
        val notifId = intent.getIntExtra(AlarmScheduler.EXTRA_NOTIF_ID, 0)
        val medId = intent.getStringExtra(AlarmScheduler.EXTRA_MED_ID) ?: ""
        val medName = intent.getStringExtra(AlarmScheduler.EXTRA_MED_NAME) ?: "Medicine"
        val dosage = intent.getStringExtra(AlarmScheduler.EXTRA_DOSAGE) ?: ""
        val meal = intent.getStringExtra(AlarmScheduler.EXTRA_MEAL) ?: ""
        val dateIso = intent.getStringExtra(AlarmScheduler.EXTRA_DATE_ISO) ?: ""
        val timeIso = intent.getStringExtra(AlarmScheduler.EXTRA_TIME_ISO) ?: ""
        val snoozeMin = intent.getIntExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, 15).coerceIn(5, 120)
        val sticky = intent.getBooleanExtra(AlarmScheduler.EXTRA_STICKY, false)
        val photoRel = intent.getStringExtra(AlarmScheduler.EXTRA_PHOTO_REL) ?: ""

        findViewById<TextView>(R.id.alarm_med_name).text = medName
        val detailText = listOf(dosage, meal).filter { it.isNotBlank() }.joinToString("  •  ")
        findViewById<TextView>(R.id.alarm_med_detail).text =
            if (detailText.isNotBlank()) detailText else "Time to take your medicine"

        val strMap = com.mondallabs.medicinereminder.data.SnapshotStore.readSnapshot(this)?.optJSONObject("strings")
        val timeTv = findViewById<TextView>(R.id.alarm_time_label)
        timeTv.text = if (isPreview) {
            strMap?.optString("alarmPreviewHeader", "PREVIEW ALARM")?.ifBlank { "PREVIEW ALARM" } ?: "PREVIEW ALARM"
        } else {
            strMap?.optString("alarmHeader", "TIME FOR YOUR MEDICINE")?.ifBlank { "TIME FOR YOUR MEDICINE" } ?: "TIME FOR YOUR MEDICINE"
        }

        val photoView = findViewById<ImageView>(R.id.alarm_med_photo)
        val loaded = loadSafeThumbnail(this, photoRel)
        if (loaded != null) {
            photoView.scaleType = ImageView.ScaleType.CENTER_CROP
            photoView.setImageBitmap(loaded)
            photoView.visibility = View.VISIBLE
        } else {
            photoView.scaleType = ImageView.ScaleType.FIT_CENTER
            photoView.setImageResource(R.drawable.ic_brand_mark_tile)
            photoView.visibility = View.VISIBLE
        }

        val takenBtn = findViewById<Button>(R.id.btn_alarm_taken)
        val snoozeBtn = findViewById<Button>(R.id.btn_alarm_snooze)
        takenBtn.text = strMap?.optString("alarmTakenBtn", "MARK TAKEN  ✓")?.ifBlank { "MARK TAKEN  ✓" } ?: "MARK TAKEN  ✓"
        val snoozeFmt = strMap?.optString("alarmSnoozeFmt", "")?.ifBlank { "" }
        snoozeBtn.text = if (snoozeFmt != null) {
            snoozeFmt.replace("{min}", snoozeMin.toString())
        } else {
            val snoozePrefix = strMap?.optString("alarmSnoozePrefix", "Snooze ") ?: "Snooze "
            "${snoozePrefix}${snoozeMin} min"
        }

        takenBtn.setOnClickListener {
            AlarmSoundService.stop(this)
            if (!isPreview && medId.isNotEmpty()) {
                sendBroadcast(
                    Intent(this, MedicineActionReceiver::class.java).apply {
                        action = AlarmScheduler.ACTION_MARK_TAKEN
                        putExtra(AlarmScheduler.EXTRA_NOTIF_ID, notifId)
                        putExtra(AlarmScheduler.EXTRA_MED_ID, medId)
                        putExtra(AlarmScheduler.EXTRA_DATE_ISO, dateIso)
                        putExtra(AlarmScheduler.EXTRA_TIME_ISO, timeIso)
                        putExtra(AlarmScheduler.EXTRA_SOURCE, "alarm")
                    },
                )
            }
            finish()
        }

        snoozeBtn.setOnClickListener {
            AlarmSoundService.stop(this)
            if (!isPreview && medId.isNotEmpty()) {
                sendBroadcast(
                    Intent(this, MedicineActionReceiver::class.java).apply {
                        action = AlarmScheduler.ACTION_SNOOZE
                        putExtra(AlarmScheduler.EXTRA_NOTIF_ID, notifId)
                        putExtra(AlarmScheduler.EXTRA_MED_ID, medId)
                        putExtra(AlarmScheduler.EXTRA_MED_NAME, medName)
                        putExtra(AlarmScheduler.EXTRA_DOSAGE, dosage)
                        putExtra(AlarmScheduler.EXTRA_MEAL, meal)
                        putExtra(AlarmScheduler.EXTRA_DATE_ISO, dateIso)
                        putExtra(AlarmScheduler.EXTRA_TIME_ISO, timeIso)
                        putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, snoozeMin)
                        putExtra(AlarmScheduler.EXTRA_FULL_SCREEN, true)
                        putExtra(AlarmScheduler.EXTRA_STICKY, sticky)
                        putExtra(AlarmScheduler.EXTRA_PHOTO_REL, photoRel)
                        putExtra(AlarmScheduler.EXTRA_SOURCE, "alarm")
                    },
                )
            }
            finish()
        }
    }

    companion object {
        fun loadSafeThumbnail(context: Context, relPath: String): android.graphics.Bitmap? {
            if (relPath.isBlank() || relPath.contains("/") || relPath.contains("\\") || relPath.contains("..")) {
                return null
            }
            return try {
                val baseDir = File(context.filesDir, "medicine_photos")
                val file = File(baseDir, relPath)
                val baseCanonical = baseDir.canonicalPath
                val fileCanonical = file.canonicalPath
                if (!fileCanonical.startsWith("$baseCanonical${File.separator}")) {
                    return null
                }
                if (file.exists() && file.length() in 1..524_288) {
                    BitmapFactory.decodeFile(file.absolutePath)
                } else {
                    null
                }
            } catch (_: Throwable) {
                null
            }
        }
    }
}
