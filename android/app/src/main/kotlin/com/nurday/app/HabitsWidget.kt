package com.nurday.app

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import org.json.JSONArray
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Home-screen widget: "N of M habits done today" and the next prayer. The
 * app stores the count (valid until midnight, then the zero count) and
 * today's and tomorrow's prayer times; tapping opens Habits. Nothing is
 * fetched.
 */
class HabitsWidget : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences,
    ) {
        val now = System.currentTimeMillis()
        var name = ""
        var time = ""
        try {
            val times = JSONArray(widgetData.getString("np_times", "[]"))
            for (i in 0 until times.length()) {
                val o = times.getJSONObject(i)
                val t = o.getLong("t")
                if (t > now) {
                    name = o.getString("n")
                    time = SimpleDateFormat("HH:mm", Locale.getDefault()).format(Date(t))
                    break
                }
            }
        } catch (e: Exception) {
            // Leave the prayer line blank rather than crash the launcher.
        }
        val title = widgetData.getString("hb_title", "Today's habits") ?: "Today's habits"
        val until = widgetData.getString("hb_until", "0")?.toLongOrNull() ?: 0L
        // After midnight the stored count is yesterday's: show today's zero.
        val count = if (now < until) {
            widgetData.getString("hb_count", "") ?: ""
        } else {
            widgetData.getString("hb_reset", "") ?: ""
        }
        val nextTitle = widgetData.getString("np_title", "Next prayer") ?: "Next prayer"
        val empty = widgetData.getString("np_empty", "Open Nurday to set your city")
            ?: "Open Nurday to set your city"
        val prayerLine = if (name.isEmpty()) empty else "$nextTitle: $name  $time"
        appWidgetIds.forEach { id ->
            val views = RemoteViews(context.packageName, R.layout.habits_widget).apply {
                setTextViewText(R.id.hb_title, title)
                setTextViewText(R.id.hb_count, count)
                setTextViewText(R.id.hb_prayer, prayerLine)
                setOnClickPendingIntent(
                    R.id.hb_root,
                    HomeWidgetLaunchIntent.getActivity(
                        context,
                        MainActivity::class.java,
                        Uri.parse("nurday://habits"),
                    ),
                )
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
