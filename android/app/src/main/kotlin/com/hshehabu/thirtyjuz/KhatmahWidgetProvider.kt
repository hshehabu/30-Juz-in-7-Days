package com.hshehabu.thirtyjuz

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.util.TypedValue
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
 * Home-screen widget in the app's soft style (and a dark one at night). In one
 * row: the khatmah's progress as a ring, today's pages and a round "Mark done"
 * button. At two rows or more it is the app's Today card: where the reading
 * starts and ends, over a progress bar. The Flutter side pre-computes localized
 * content for every date of the khatmah, so this provider only picks the entry
 * for today and the widget rolls over at midnight without the app running.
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
                    SizeF(150f, 40f) to build(context, entry, tall = false, narrow = true),
                    SizeF(230f, 40f) to build(context, entry, tall = false),
                    SizeF(150f, 144f) to build(context, entry, tall = true),
                ),
            )
          } else {
            build(context, entry, tall = false)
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

  /** [narrow]: no room for the ring beside the text. */
  private fun build(
      context: Context,
      entry: JSONObject,
      tall: Boolean,
      narrow: Boolean = false,
  ): RemoteViews =
      RemoteViews(
              context.packageName,
              if (tall) R.layout.khatmah_widget_tall else R.layout.khatmah_widget,
          )
          .apply {
            setOnClickPendingIntent(
                android.R.id.background,
                HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java),
            )
            // Follow the app language, not the device locale.
            setInt(
                android.R.id.background,
                "setLayoutDirection",
                if (entry.optBoolean("rtl", false)) View.LAYOUT_DIRECTION_RTL
                else View.LAYOUT_DIRECTION_LTR,
            )

            setTextViewText(
                R.id.widget_range,
                entry.optString("range").ifBlank { context.getString(R.string.widget_open_app) },
            )
            if (narrow) setTextViewTextSize(R.id.widget_range, TypedValue.COMPLEX_UNIT_SP, 14f)
            // The tall layout has the day on its own line, so its subtitle
            // leaves the day out.
            val detail = entry.optString(if (tall) "sub" else "detail")
            setTextViewText(R.id.widget_detail, detail)
            show(R.id.widget_detail, detail.isNotBlank())

            if (tall) bindRoute(context, entry)

            // Pages read in this khatmah.
            val progress = entry.optInt("progress", 0)
            show(R.id.widget_progress_group, entry.optBoolean("showProgress", false) && !narrow)
            setProgressBar(R.id.widget_progress, 100, progress, false)
            setTextViewText(R.id.widget_percent, "$progress%")

            bindButton(context, entry)
          }

  /** The tall layout: the day, then the two ends of the reading or a message. */
  private fun RemoteViews.bindRoute(context: Context, entry: JSONObject) {
    val hasRoute = entry.has("fromName")
    // Before the start, the date is the news.
    val header = entry.optString(if (hasRoute && entry.optInt("day", 0) == 0) "detail" else "header")
    setTextViewText(R.id.widget_header, header.ifBlank { context.getString(R.string.widget_name) })
    // "Khatmah completed" is the message itself: no need for it twice.
    show(R.id.widget_top, header != entry.optString("range"))
    show(R.id.widget_route, hasRoute)
    show(R.id.widget_message, !hasRoute)
    setTextViewText(R.id.widget_from_name, entry.optString("fromName"))
    setTextViewText(R.id.widget_from_page, entry.optString("fromPage"))
    setTextViewText(R.id.widget_to_name, entry.optString("toName"))
    setTextViewText(R.id.widget_to_page, entry.optString("toPage"))
  }

  /** "Mark done", or a quiet check once the day is read. */
  private fun RemoteViews.bindButton(context: Context, entry: JSONObject) {
    val day = entry.optInt("day", 0)
    val canMark = entry.optBoolean("canMark", false) && day > 0
    val done = entry.optBoolean("done", false)
    show(R.id.widget_mark_button, canMark || done)
    if (canMark) {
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
    } else if (done) {
      setImageViewResource(R.id.widget_mark_button, R.drawable.widget_ic_done)
      setInt(
          R.id.widget_mark_button,
          "setBackgroundResource",
          R.drawable.widget_done_background,
      )
      setContentDescription(R.id.widget_mark_button, entry.optString("range"))
    }
  }

  private fun RemoteViews.show(id: Int, visible: Boolean) =
      setViewVisibility(id, if (visible) View.VISIBLE else View.GONE)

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
