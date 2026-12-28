package com.mondallabs.medicinereminder.alarm

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.mondallabs.medicinereminder.data.SnapshotStore
import com.mondallabs.medicinereminder.widgets.WidgetRenderer
import java.util.concurrent.Executors

/** Re-arms all persisted future alarms & redraws widgets after reboot, time change, or upgrade. */
class BootAndTimeReceiver : BroadcastReceiver() {
    companion object {
        private val executor = Executors.newSingleThreadExecutor()
    }

    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        val isQuickboot = action == "android.intent.action.QUICKBOOT_POWERON"
        if (action == Intent.ACTION_BOOT_COMPLETED ||
            isQuickboot ||
            action == Intent.ACTION_TIME_CHANGED ||
            action == Intent.ACTION_TIMEZONE_CHANGED ||
            action == Intent.ACTION_MY_PACKAGE_REPLACED
        ) {
            // Throttle non-protected QUICKBOOT_POWERON broadcasts to prevent battery/CPU abuse.
            if (isQuickboot && !SnapshotStore.shouldRunBootReschedule(context, System.currentTimeMillis())) {
                return
            }
            val appCtx = context.applicationContext
            val pending = goAsync()
            executor.execute {
                try {
                    AlarmScheduler.ensureChannels(appCtx)
                    AlarmScheduler.rescheduleFromStore(appCtx)
                    WidgetRenderer.refreshAll(appCtx)
                } finally {
                    pending.finish()
                }
            }
        }
    }
}
