package com.mondallabs.medicinereminder.alarm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.mondallabs.medicinereminder.widgets.WidgetRenderer

/** Re-arms all persisted future alarms & redraws widgets after reboot, time change, or upgrade. */
class BootAndTimeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            action == "android.intent.action.QUICKBOOT_POWERON" ||
            action == Intent.ACTION_TIME_CHANGED ||
            action == Intent.ACTION_TIMEZONE_CHANGED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            AlarmScheduler.ensureChannels(context)
            AlarmScheduler.rescheduleFromStore(context)
            WidgetRenderer.refreshAll(context)
        }
    }
}
