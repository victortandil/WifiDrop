package com.victortandil.wifidrop

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

/** Widget de inicio: abrir WiFiDrop o mandar lo copiado. */
class WiFiDropWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.wifidrop_widget)
            views.setOnClickPendingIntent(R.id.w_open, intentFor(context, "open", 10))
            views.setOnClickPendingIntent(R.id.w_clip, intentFor(context, "clipboard", 11))
            manager.updateAppWidget(id, views)
        }
    }

    private fun intentFor(c: Context, action: String, code: Int): PendingIntent {
        val i = Intent(c, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            putExtra("wifidrop_quick", action)
        }
        return PendingIntent.getActivity(c, code, i, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }
}
