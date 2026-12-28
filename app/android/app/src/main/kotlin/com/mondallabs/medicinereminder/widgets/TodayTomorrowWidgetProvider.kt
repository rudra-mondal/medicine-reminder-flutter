package com.mondallabs.medicinereminder.widgets

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context

class TodayTomorrowWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, appWidgetManager: AppWidgetManager, appWidgetIds: IntArray) {
        WidgetRenderer.refreshTodayScheduleIds(context, appWidgetManager, appWidgetIds)
    }
}
