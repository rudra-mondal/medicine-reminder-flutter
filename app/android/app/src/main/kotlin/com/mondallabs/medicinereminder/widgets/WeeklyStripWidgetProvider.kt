package com.mondallabs.medicinereminder.widgets

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context

class WeeklyStripWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        WidgetRenderer.refreshWeeklyStripIds(context, appWidgetManager, appWidgetIds)
    }
}
