package com.hshehabu.thirtyjuz

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetBackgroundIntent
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import org.json.JSONObject

/**
 * Home-screen widget. In one row: today's pages, the day and surahs, a round
 * "Mark done" button and the khatmah's progress as a thin bar. At two rows
 * or more the same things in a roomier layout, so a larger widget is filled
 * rather than padded. The Flutter side pre-computes localized content for
 * every date of the khatmah, so this provider only picks the entry for today
 * and the widget rolls over at midnight without the app running.
 */
class KhatmahWidgetProvider : HomeWidgetProvider() {

  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    val entry = currentEntry(widgetData.getString(DATA_KEY, null))

    appWidgetIds.forEach { widgetId ->
      val views =
          if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // The launcher picks the layout that fits the widget's size.
            RemoteViews(
                mapOf(
                    SizeF(150f, 40f) to build(context, R.layout.khatmah_widget, entry, tall = false),
                    SizeF(150f, 130f) to build(context, R.layout.khatmah_widget_tall, entry, tall = true),
                ),
            )
          } else {
            build(context, R.layout.khatmah_widget, entry, tall = false)
          }
      appWidgetManager.updateAppWidget(widgetId, views)
    }
  }

  override fun onAppWidgetOptionsChanged(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetId: Int,
      newOptions: Bundle,
  ) {
    // Resized: redraw so the right layout is used.
    val prefs = context.getSharedPreferences("HomeWidgetPreferences", Context.MODE_PRIVATE)
    onUpdate(context, appWidgetManager, intArrayOf(appWidgetId), prefs)
  }

  private fun build(context: Context, layout: Int, entry: JSONObject, tall: Boolean): RemoteViews =
      RemoteViews(context.packageName, layout).apply {
        setOnClickPendingIntent(
            android.R.id.background,
            HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
        )

        setTextViewText(
            R.id.widget_range,
            entry.optString("range").ifBlank { context.getString(R.string.widget_open_app) },
        )

        // The tall layout has the day on its own line, so its subtitle
        // leaves the day out.
        val detail = entry.optString(if (tall) "sub" else "detail")
        setTextViewText(R.id.widget_detail, detail)
        setViewVisibility(R.id.widget_detail, if (detail.isBlank()) View.GONE else View.VISIBLE)
        if (tall) {
          setTextViewText(
              R.id.widget_header,
              entry.optString("header").ifBlank { context.getString(R.string.widget_name) },
          )
        }

        // Follow the app language, not the device locale.
        setInt(
            android.R.id.background,
            "setLayoutDirection",
            if (entry.optBoolean("rtl", false)) View.LAYOUT_DIRECTION_RTL
            else View.LAYOUT_DIRECTION_LTR,
        )

        // Pages read in this khatmah, as a thin bar.
        if (entry.optBoolean("showProgress", false)) {
          setViewVisibility(R.id.widget_progress, View.VISIBLE)
          setProgressBar(R.id.widget_progress, 100, entry.optInt("progress", 0), false)
        } else {
          setViewVisibility(R.id.widget_progress, View.GONE)
        }

        val day = entry.optInt("day", 0)
        if (entry.optBoolean("canMark", false) && day > 0) {
          setViewVisibility(R.id.widget_mark_button, View.VISIBLE)
          setContentDescription(
              R.id.widget_mark_button,
              entry.optString("markLabel").ifBlank { context.getString(R.string.widget_mark_done) },
          )
          setOnClickPendingIntent(
              R.id.widget_mark_button,
              HomeWidgetBackgroundIntent.getBroadcast(
                  context,
                  Uri.parse("thirtyjuz://markdone?day=$day"),
              ),
          )
        } else {
          // Keep the space in the tall layout so the header stays put.
          setViewVisibility(R.id.widget_mark_button, if (tall) View.INVISIBLE else View.GONE)
        }
      }

  companion object {
    private const val DATA_KEY = "khatmah_widget"

    /** Picks today's entry, or the before/after state outside the khatmah. */
    fun currentEntry(raw: String?): JSONObject {
      if (raw.isNullOrBlank()) return JSONObject()
      return try {
        val root = JSONObject(raw)
        val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val dates = root.optJSONObject("dates")
        val start = root.optString("start")
        when {
          dates != null && dates.has(today) -> dates.getJSONObject(today)
          start.isNotEmpty() && today < start -> root.optJSONObject("before") ?: JSONObject()
          else -> root.optJSONObject("after") ?: JSONObject()
        }
      } catch (e: Exception) {
        JSONObject()
      }
    }
  }
}
