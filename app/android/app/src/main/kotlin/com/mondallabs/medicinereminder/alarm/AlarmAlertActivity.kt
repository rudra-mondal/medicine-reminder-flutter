package com.mondallabs.medicinereminder.alarm

import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Bundle
import android.view.KeyEvent
import android.view.LayoutInflater
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.Button
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import android.window.OnBackInvokedDispatcher
import com.mondallabs.medicinereminder.R
import com.mondallabs.medicinereminder.data.SnapshotStore
import org.json.JSONArray
import java.io.File

/**
 * Lightweight native full-screen lock-screen wake alarm UI.
 * Launches instantaneously on 2 GB RAM with zero Flutter engine cold-start overhead.
 * Displays a single hero view for 1 medicine, or a combined scrollable list with
 * MARK ALL TAKEN & Snooze ALL when 2+ medicines share the alarm (or overlap live).
 */
class AlarmAlertActivity : Activity() {
    private var currentIsPreview = false
    private var currentNotifId = 0
    private var currentSnoozeMin = 15
    private var currentSticky = false
    private var activeItems: JSONArray = JSONArray()
    private var handledByAction = false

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
        applySystemInsets()
        applyResponsiveWidth()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(
                OnBackInvokedDispatcher.PRIORITY_DEFAULT,
            ) {
                handleDismissToNotification()
            }
        }

        if (savedInstanceState != null) {
            currentIsPreview = savedInstanceState.getBoolean("state_is_preview", false)
            currentNotifId = savedInstanceState.getInt("state_notif_id", 0)
            currentSnoozeMin = savedInstanceState.getInt("state_snooze_min", 15).coerceIn(5, 120)
            currentSticky = savedInstanceState.getBoolean("state_sticky", false)
            val savedItems = AlarmGroupingModels.parseItemsSafely(
                savedInstanceState.getString("state_active_items"),
            )
            if (savedItems.length() > 0) {
                bindIntent(
                    Intent().apply {
                        putExtra("is_preview", currentIsPreview)
                        putExtra(AlarmScheduler.EXTRA_NOTIF_ID, currentNotifId)
                        putExtra(AlarmScheduler.EXTRA_STICKY, currentSticky)
                        putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, currentSnoozeMin)
                        putExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON, savedItems.toString())
                    },
                    mergeWithExisting = false,
                )
                return
            }
        }

        bindIntent(intent, mergeWithExisting = false)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putBoolean("state_is_preview", currentIsPreview)
        outState.putInt("state_notif_id", currentNotifId)
        outState.putInt("state_snooze_min", currentSnoozeMin)
        outState.putBoolean("state_sticky", currentSticky)
        outState.putString("state_active_items", activeItems.toString())
    }

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        applyResponsiveWidth()
    }

    private fun applyResponsiveWidth() {
        val root = findViewById<View>(R.id.alarm_content_root) ?: return
        val maxPx = (520 * resources.displayMetrics.density).toInt()
        val widthPx = resources.displayMetrics.widthPixels
        val lp = root.layoutParams ?: return
        val desired = if (widthPx > maxPx) maxPx else android.view.ViewGroup.LayoutParams.MATCH_PARENT
        if (lp.width != desired) {
            lp.width = desired
            root.layoutParams = lp
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handledByAction = false
        bindIntent(intent, mergeWithExisting = true)
    }

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        // Replaces deprecated onBackPressed() for API 24–32 cleanly with zero compiler warning.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU &&
            event.keyCode == KeyEvent.KEYCODE_BACK &&
            event.action == KeyEvent.ACTION_UP &&
            !event.isCanceled
        ) {
            handleDismissToNotification()
            return true
        }
        return super.dispatchKeyEvent(event)
    }

    private fun handleDismissToNotification() {
        // Never leave AlarmSoundService blasting unseen after Back gesture/button.
        AlarmSoundService.stop(this)
        if (!currentIsPreview && activeItems.length() > 0 && !handledByAction) {
            handledByAction = true
            val first = activeItems.optJSONObject(0)
            MedicineActionReceiver.postFallbackReminder(
                context = this,
                notifId = if (currentNotifId > 0) currentNotifId else 200,
                medId = first?.optString("medicineId", "") ?: "",
                medName = first?.optString("medicineName", "Medicine") ?: "Medicine",
                dosage = first?.optString("dosageLabel", "") ?: "",
                meal = first?.optString("mealLabel", "") ?: "",
                dateIso = first?.optString("dateIso", "") ?: "",
                timeIso = first?.optString("timeIso", "") ?: "",
                snoozeMin = currentSnoozeMin,
                sticky = currentSticky || AlarmGroupingModels.hasAnySticky(activeItems),
                photoRel = first?.optString("photoRelPath", "") ?: "",
                groupItemsJson = activeItems.toString(),
            )
        }
        finish()
    }

    private fun applySystemInsets() {
        val root = findViewById<View>(R.id.alarm_content_root) ?: return
        val baseLeft = root.paddingLeft
        val baseTop = root.paddingTop
        val baseRight = root.paddingRight
        val baseBottom = root.paddingBottom
        root.setOnApplyWindowInsetsListener { v, insets ->
            val topInset: Int
            val bottomInset: Int
            val leftInset: Int
            val rightInset: Int
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val bars = insets.getInsets(
                    WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout(),
                )
                leftInset = bars.left
                topInset = bars.top
                rightInset = bars.right
                bottomInset = bars.bottom
            } else {
                @Suppress("DEPRECATION")
                leftInset = insets.systemWindowInsetLeft
                @Suppress("DEPRECATION")
                topInset = insets.systemWindowInsetTop
                @Suppress("DEPRECATION")
                rightInset = insets.systemWindowInsetRight
                @Suppress("DEPRECATION")
                bottomInset = insets.systemWindowInsetBottom
            }
            v.setPadding(
                baseLeft + leftInset,
                baseTop + topInset,
                baseRight + rightInset,
                baseBottom + bottomInset,
            )
            insets
        }
    }

    private fun bindIntent(incoming: Intent, mergeWithExisting: Boolean) {
        val snap = SnapshotStore.readSnapshot(this)
        val isBn = snap?.optString("localeCode", "en") == "bn"
        val strMap = snap?.optJSONObject("strings")

        currentIsPreview = incoming.getBooleanExtra("is_preview", false)
        currentNotifId = incoming.getIntExtra(AlarmScheduler.EXTRA_NOTIF_ID, 0)
        currentSticky = incoming.getBooleanExtra(AlarmScheduler.EXTRA_STICKY, false)
        val fallbackSnooze = incoming.getIntExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, 15).coerceIn(5, 120)

        val incomingItems = AlarmGroupingModels.parseItemsSafely(
            incoming.getStringExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON),
        )
        if (incomingItems.length() == 0) {
            val medId = incoming.getStringExtra(AlarmScheduler.EXTRA_MED_ID) ?: ""
            val medName = incoming.getStringExtra(AlarmScheduler.EXTRA_MED_NAME)
                ?: (if (isBn) "ওষুধ" else "Medicine")
            incomingItems.put(
                AlarmGroupingModels.itemToJson(
                    notifId = currentNotifId,
                    role = "primary",
                    medId = medId.ifEmpty { if (currentIsPreview) "__preview__" else "" },
                    medName = medName,
                    dosage = incoming.getStringExtra(AlarmScheduler.EXTRA_DOSAGE) ?: "",
                    meal = incoming.getStringExtra(AlarmScheduler.EXTRA_MEAL) ?: "",
                    dateIso = incoming.getStringExtra(AlarmScheduler.EXTRA_DATE_ISO) ?: "",
                    timeIso = incoming.getStringExtra(AlarmScheduler.EXTRA_TIME_ISO) ?: "",
                    snoozeMin = fallbackSnooze,
                    fullScreen = true,
                    sticky = currentSticky,
                    photoRel = incoming.getStringExtra(AlarmScheduler.EXTRA_PHOTO_REL) ?: "",
                ),
            )
        }

        activeItems = if (mergeWithExisting && !currentIsPreview) {
            AlarmGroupingModels.mergeItems(activeItems, incomingItems, snap)
        } else {
            incomingItems
        }
        if (activeItems.length() == 0) {
            finish()
            return
        }

        currentSnoozeMin = AlarmGroupingModels.computeShortestSnoozeMinutes(activeItems, fallbackSnooze)
        val isGrouped = activeItems.length() >= 2

        val timeTv = findViewById<TextView>(R.id.alarm_time_label)
        timeTv.letterSpacing = if (isBn) 0f else 0.08f
        timeTv.text = if (currentIsPreview) {
            strMap?.optString("alarmPreviewHeader", "")?.takeIf { it.isNotBlank() }
                ?: if (isBn) "অ্যালার্ম প্রিভিউ" else "PREVIEW ALARM"
        } else {
            strMap?.optString("alarmHeader", "")?.takeIf { it.isNotBlank() }
                ?: if (isBn) "ওষুধ খাওয়ার সময় হয়েছে" else "TIME FOR YOUR MEDICINE"
        }

        val singleBlock = findViewById<View>(R.id.alarm_single_block)
        val groupBlock = findViewById<View>(R.id.alarm_group_block)
        val photoDesc = strMap?.optString("alarmPhotoDesc", "")?.takeIf { it.isNotBlank() }
            ?: if (isBn) "ওষুধের ছবি" else "Medicine photo"
        val fallbackDetail = strMap?.optString("alarmHeader", "")?.takeIf { it.isNotBlank() }
            ?: if (isBn) "ওষুধ খাওয়ার সময় হয়েছে" else "Time to take your medicine"

        if (!isGrouped) {
            singleBlock.visibility = View.VISIBLE
            groupBlock.visibility = View.GONE
            val item = activeItems.optJSONObject(0)!!
            val medName = item.optString("medicineName", if (isBn) "ওষুধ" else "Medicine")
            val dosage = item.optString("dosageLabel", "")
            val meal = item.optString("mealLabel", "")
            val photoRel = item.optString("photoRelPath", "")

            findViewById<TextView>(R.id.alarm_med_name).text = medName
            val detailText = listOf(dosage, meal).filter { it.isNotBlank() }.joinToString("  •  ")
            findViewById<TextView>(R.id.alarm_med_detail).text =
                if (detailText.isNotBlank()) detailText else fallbackDetail

            val photoView = findViewById<ImageView>(R.id.alarm_med_photo)
            photoView.contentDescription = photoDesc
            bindPhoto(photoView, photoRel, fallbackPadDp = 14)
        } else {
            singleBlock.visibility = View.GONE
            groupBlock.visibility = View.VISIBLE
            val headingFmt = strMap?.optString("alarmGroupCountFmt", "")?.takeIf { it.isNotBlank() }
            findViewById<TextView>(R.id.alarm_group_heading).text =
                headingFmt?.replace("{n}", activeItems.length().toString())
                    ?: if (isBn) "${activeItems.length()}টি ওষুধ একসাথে" else "${activeItems.length()} medicines due"

            val listContainer = findViewById<LinearLayout>(R.id.alarm_group_list)
            listContainer.removeAllViews()
            val inflater = LayoutInflater.from(this)
            for (i in 0 until activeItems.length()) {
                val item = activeItems.optJSONObject(i) ?: continue
                val row = inflater.inflate(R.layout.alarm_group_item, listContainer, false)
                val nameTv = row.findViewById<TextView>(R.id.group_item_name)
                val detailTv = row.findViewById<TextView>(R.id.group_item_detail)
                val img = row.findViewById<ImageView>(R.id.group_item_photo)

                nameTv.text = item.optString("medicineName", if (isBn) "ওষুধ" else "Medicine")
                val detailText = listOf(
                    item.optString("dosageLabel", ""),
                    item.optString("mealLabel", ""),
                ).filter { it.isNotBlank() }.joinToString("  •  ")
                detailTv.text = if (detailText.isNotBlank()) detailText else fallbackDetail
                img.contentDescription = photoDesc
                bindPhoto(img, item.optString("photoRelPath", ""), fallbackPadDp = 6)
                listContainer.addView(row)
            }
        }

        val takenBtn = findViewById<Button>(R.id.btn_alarm_taken)
        val snoozeBtn = findViewById<Button>(R.id.btn_alarm_snooze)
        if (isGrouped) {
            takenBtn.text = strMap?.optString("alarmMarkAllBtn", "")?.takeIf { it.isNotBlank() }
                ?: if (isBn) "সবগুলো খেয়েছি  ✓" else "MARK ALL TAKEN  ✓"
            val snoozeAllFmt = strMap?.optString("alarmSnoozeAllFmt", "")?.takeIf { it.isNotBlank() }
            snoozeBtn.text = snoozeAllFmt?.replace("{min}", currentSnoozeMin.toString())
                ?: if (isBn) "সবগুলো $currentSnoozeMin মিনিট পরে মনে করাও" else "Snooze ALL $currentSnoozeMin min"
        } else {
            takenBtn.text = strMap?.optString("alarmTakenBtn", "")?.takeIf { it.isNotBlank() }
                ?: if (isBn) "খেয়েছি  ✓" else "MARK TAKEN  ✓"
            val snoozeFmt = strMap?.optString("alarmSnoozeFmt", "")?.takeIf { it.isNotBlank() }
            snoozeBtn.text = snoozeFmt?.replace("{min}", currentSnoozeMin.toString())
                ?: if (isBn) "$currentSnoozeMin মিনিট পরে মনে করাও" else "Snooze $currentSnoozeMin min"
        }

        takenBtn.setOnClickListener {
            handledByAction = true
            AlarmSoundService.stop(this)
            if (!currentIsPreview && activeItems.length() > 0) {
                if (activeItems.length() >= 2) {
                    sendBroadcast(
                        Intent(this, MedicineActionReceiver::class.java).apply {
                            action = AlarmScheduler.ACTION_MARK_ALL_TAKEN
                            putExtra(AlarmScheduler.EXTRA_NOTIF_ID, currentNotifId)
                            putExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON, activeItems.toString())
                            putExtra(AlarmScheduler.EXTRA_SOURCE, "alarm")
                        },
                    )
                } else {
                    val item = activeItems.optJSONObject(0)!!
                    val medId = item.optString("medicineId", "")
                    if (medId.isNotEmpty() && medId != "__preview__") {
                        sendBroadcast(
                            Intent(this, MedicineActionReceiver::class.java).apply {
                                action = AlarmScheduler.ACTION_MARK_TAKEN
                                putExtra(AlarmScheduler.EXTRA_NOTIF_ID, currentNotifId)
                                putExtra(AlarmScheduler.EXTRA_MED_ID, medId)
                                putExtra(AlarmScheduler.EXTRA_DATE_ISO, item.optString("dateIso", ""))
                                putExtra(AlarmScheduler.EXTRA_TIME_ISO, item.optString("timeIso", ""))
                                putExtra(AlarmScheduler.EXTRA_SOURCE, "alarm")
                            },
                        )
                    }
                }
            }
            finish()
        }

        snoozeBtn.setOnClickListener {
            handledByAction = true
            AlarmSoundService.stop(this)
            if (!currentIsPreview && activeItems.length() > 0) {
                if (activeItems.length() >= 2) {
                    sendBroadcast(
                        Intent(this, MedicineActionReceiver::class.java).apply {
                            action = AlarmScheduler.ACTION_SNOOZE_ALL
                            putExtra(AlarmScheduler.EXTRA_NOTIF_ID, currentNotifId)
                            putExtra(AlarmScheduler.EXTRA_GROUP_ITEMS_JSON, activeItems.toString())
                            putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, currentSnoozeMin)
                            putExtra(AlarmScheduler.EXTRA_SOURCE, "alarm")
                        },
                    )
                } else {
                    val item = activeItems.optJSONObject(0)!!
                    val medId = item.optString("medicineId", "")
                    if (medId.isNotEmpty() && medId != "__preview__") {
                        sendBroadcast(
                            Intent(this, MedicineActionReceiver::class.java).apply {
                                action = AlarmScheduler.ACTION_SNOOZE
                                putExtra(AlarmScheduler.EXTRA_NOTIF_ID, currentNotifId)
                                putExtra(AlarmScheduler.EXTRA_MED_ID, medId)
                                putExtra(AlarmScheduler.EXTRA_MED_NAME, item.optString("medicineName", "Medicine"))
                                putExtra(AlarmScheduler.EXTRA_DOSAGE, item.optString("dosageLabel", ""))
                                putExtra(AlarmScheduler.EXTRA_MEAL, item.optString("mealLabel", ""))
                                putExtra(AlarmScheduler.EXTRA_DATE_ISO, item.optString("dateIso", ""))
                                putExtra(AlarmScheduler.EXTRA_TIME_ISO, item.optString("timeIso", ""))
                                putExtra(AlarmScheduler.EXTRA_SNOOZE_MIN, currentSnoozeMin)
                                putExtra(AlarmScheduler.EXTRA_FULL_SCREEN, true)
                                putExtra(AlarmScheduler.EXTRA_STICKY, currentSticky)
                                putExtra(AlarmScheduler.EXTRA_PHOTO_REL, item.optString("photoRelPath", ""))
                                putExtra(AlarmScheduler.EXTRA_SOURCE, "alarm")
                            },
                        )
                    }
                }
            }
            finish()
        }
    }

    private fun bindPhoto(photoView: ImageView, relPath: String, fallbackPadDp: Int) {
        val loaded = loadSafeThumbnail(this, relPath)
        if (loaded != null) {
            photoView.setPadding(0, 0, 0, 0)
            photoView.scaleType = ImageView.ScaleType.CENTER_CROP
            photoView.setImageBitmap(loaded)
        } else {
            val padPx = (fallbackPadDp * resources.displayMetrics.density).toInt()
            photoView.setPadding(padPx, padPx, padPx, padPx)
            photoView.scaleType = ImageView.ScaleType.FIT_CENTER
            photoView.setImageResource(R.drawable.ic_brand_mark_tile)
        }
        photoView.visibility = View.VISIBLE
    }

    companion object {
        private const val MAX_THUMB_BYTES = 524_288L
        private const val TARGET_PX = 272

        /**
         * Safely loads a medicine thumbnail using sampled decoding (`inSampleSize`).
         * Checks Flutter's Android `app_flutter/medicine_photos` first (where
         * `getApplicationDocumentsDirectory()` writes), with fallback to `filesDir/medicine_photos`.
         */
        fun loadSafeThumbnail(context: Context, relPath: String): Bitmap? {
            if (relPath.isBlank() || relPath.contains("/") || relPath.contains("\\") || relPath.contains("..")) {
                return null
            }
            val candidateDirs = listOf(
                File(context.getDir("flutter", Context.MODE_PRIVATE), "medicine_photos"),
                File(context.filesDir, "medicine_photos"),
            )
            for (baseDir in candidateDirs) {
                try {
                    val file = File(baseDir, relPath)
                    val baseCanonical = baseDir.canonicalPath
                    val fileCanonical = file.canonicalPath
                    if (!fileCanonical.startsWith("$baseCanonical${File.separator}")) continue
                    if (!file.exists() || file.length() !in 1..MAX_THUMB_BYTES) continue
                    return decodeSampled(file.absolutePath, TARGET_PX, TARGET_PX)
                } catch (_: Throwable) {
                }
            }
            return null
        }

        private fun decodeSampled(path: String, reqW: Int, reqH: Int): Bitmap? {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, bounds)
            var inSample = 1
            val (h, w) = bounds.outHeight to bounds.outWidth
            if (h > reqH || w > reqW) {
                val halfH = h / 2
                val halfW = w / 2
                while ((halfH / inSample) >= reqH && (halfW / inSample) >= reqW) {
                    inSample *= 2
                }
            }
            val opts = BitmapFactory.Options().apply { inSampleSize = inSample }
            return BitmapFactory.decodeFile(path, opts)
        }
    }
}
