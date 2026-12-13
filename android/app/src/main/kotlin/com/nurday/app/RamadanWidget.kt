package com.nurday.app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Home-screen widget: in Ramadan a live countdown to the end of suhoor
 * (Fajr) or to iftar (Maghrib); on other days to the next prayer. The app
 * stores the steps (header, prayer, time) for today and tomorrow, already
 * calculated on the phone; scheduled updates redraw it when one passes.
 */
class RamadanWidget : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val now = System.currentTimeMillis()
        var header = ""
        var name = ""
        var at = 0L
        try {
            val events = JSONArray(widgetData.getString("rd_events", "[]"))
            for (i in 0 until events.length()) {
                val o = events.getJSONObject(i)
                val t = o.getLong("t")
                if (t > now) {
                    header = o.getString("h")
                    name = o.getString("n")
                    at = t
                    break
                }
            }
        } catch (e: Exception) {
            // Leave the widget blank rather than crash the launcher.
        }
        val title = widgetData.getString("np_title", "Next prayer") ?: "Next prayer"
        val empty = widgetData.getString("np_empty", "Open Nurday to set your city")
            ?: "Open Nurday to set your city"
        val place = widgetData.getString("np_place", "") ?: ""
        appWidgetIds.forEach { id ->
            val views = RemoteViews(context.packageName, R.layout.ramadan_widget).apply {
                if (at == 0L) {
                    setTextViewText(R.id.rd_title, title)
                    setViewVisibility(R.id.rd_count, View.GONE)
                    setTextViewText(R.id.rd_line, empty)
                } else {
                    val time = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(at))
                    setTextViewText(R.id.rd_title, header)
                    setTextViewText(R.id.rd_line, "$name  $time")
                    // A countdown needs Android 7 (API 24); older phones
                    // show only the time.
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                        setViewVisibility(R.id.rd_count, View.VISIBLE)
                        setChronometer(
                            R.id.rd_count,
                            SystemClock.elapsedRealtime() + (at - now),
                            null,
                            true,
                        )
                        setChronometerCountDown(R.id.rd_count, true)
                    } else {
                        setViewVisibility(R.id.rd_count, View.GONE)
                    }
                }
                setTextViewText(R.id.rd_place, place)
                setOnClickPendingIntent(
                    R.id.rd_root,
                    HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
                )
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
