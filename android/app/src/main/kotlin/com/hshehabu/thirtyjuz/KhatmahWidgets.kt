package com.hshehabu.thirtyjuz

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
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
import java.time.LocalDate
import java.time.ZoneId
import org.json.JSONObject

/**
 * The home screen widgets, in the look of the app's Today card. The launcher says which sizes a
 * widget can have (both ways the phone is held), and each is drawn for exactly that size.
 */
abstract class KhatmahWidget : HomeWidgetProvider() {
  /** Until the launcher has said its size. */
  protected abstract val usual: SizeF

  abstract fun build(context: Context, content: WidgetContent, size: SizeF): RemoteViews

  override fun onUpdate(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetIds: IntArray,
      widgetData: SharedPreferences,
  ) {
    val content = WidgetContent.load(context)
    appWidgetIds.forEach { id ->
      val sizes = sizes(appWidgetManager.getAppWidgetOptions(id))
      val views =
          if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) RemoteViews(sizes.associateWith { build(context, content, it) })
          else build(context, content, sizes.first())
      appWidgetManager.updateAppWidget(id, views)
    }
    if (content.isStale) HomeWidgetBackgroundIntent.getBroadcast(context, Uri.parse("thirtyjuz://refresh")).send()
    WidgetTapReceiver.redrawAtMidnight(context)
  }

  override fun onAppWidgetOptionsChanged(
      context: Context,
      appWidgetManager: AppWidgetManager,
      appWidgetId: Int,
      newOptions: Bundle,
  ) = onUpdate(context, appWidgetManager, intArrayOf(appWidgetId))

  private fun sizes(options: Bundle): List<SizeF> {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      @Suppress("DEPRECATION")
      val exact = options.getParcelableArrayList<SizeF>(AppWidgetManager.OPTION_APPWIDGET_SIZES)
      if (!exact.isNullOrEmpty()) return exact.distinct().take(8)
    }
    fun size(width: String, height: String): SizeF? {
      val w = options.getInt(width)
      val h = options.getInt(height)
      return if (w > 0 && h > 0) SizeF(w.toFloat(), h.toFloat()) else null
    }
    val upright = size(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
    val sideways = size(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT)
    return listOfNotNull(upright, sideways).distinct().ifEmpty { listOf(usual) }
  }

  /** [layout], in the app's language and opening the app. */
  protected fun views(context: Context, content: WidgetContent, layout: Int) =
      RemoteViews(context.packageName, layout).apply {
        setInt(
            android.R.id.background,
            "setLayoutDirection",
            if (content.rtl) View.LAYOUT_DIRECTION_RTL else View.LAYOUT_DIRECTION_LTR,
        )
        setOnClickPendingIntent(android.R.id.background, open(context))
      }

  /** Opens the app, in the mushaf when [place] is one to read from. */
  protected fun open(context: Context, place: String? = null): PendingIntent =
      HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java, place?.let(Uri::parse))

  /** The ring of what is read, [dp] wide; hidden without one. */
  protected fun RemoteViews.ring(context: Context, state: JSONObject, dp: Float, visible: Boolean = true) {
    val percent = state.optInt("percent", -1)
    val shown = visible && percent >= 0
    show(R.id.widget_ring, shown)
    if (!shown) return
    setImageViewBitmap(R.id.widget_ring_track, WidgetArt.ring(context, dp, 1f))
    setImageViewBitmap(R.id.widget_ring_arc, WidgetArt.ring(context, dp, percent / 100f))
    setTextViewText(R.id.widget_percent, "$percent%")
  }

  /** A few words in the middle: nothing to read today, or no khatmah yet. */
  protected fun message(context: Context, content: WidgetContent): RemoteViews =
      views(context, content, R.layout.widget_message).apply {
        val state = content.state
        ring(context, state, 54f)
        show(R.id.widget_mark, !state.has("percent"))
        setTextViewText(R.id.widget_title, state.optString("title").ifEmpty { context.getString(R.string.widget_open_app) })
        setTextViewText(R.id.widget_detail, state.optString("detail"))
        show(R.id.widget_detail, state.optString("detail").isNotEmpty())
      }

  protected fun RemoteViews.show(id: Int, visible: Boolean) =
      setViewVisibility(id, if (visible) View.VISIBLE else View.GONE)

  companion object {
    private val all =
        listOf(KhatmahWidgetProvider::class.java, SittingsWidgetProvider::class.java, MapWidgetProvider::class.java)

    fun redraw(context: Context) {
      val manager = AppWidgetManager.getInstance(context)
      all.forEach { type ->
        val ids = manager.getAppWidgetIds(ComponentName(context, type))
        if (ids.isNotEmpty()) type.getDeclaredConstructor().newInstance().onUpdate(context, manager, ids)
      }
    }

    fun anyPlaced(context: Context): Boolean {
      val manager = AppWidgetManager.getInstance(context)
      return all.any { manager.getAppWidgetIds(ComponentName(context, it)).isNotEmpty() }
    }
  }
}

/** Today: how far the khatmah is, the exact ayah to read from, and a tick for the day. */
class KhatmahWidgetProvider : KhatmahWidget() {
  override val usual = SizeF(320f, 170f)

  override fun build(context: Context, content: WidgetContent, size: SizeF): RemoteViews {
    val state = content.state
    val text = context.resources.configuration.fontScale
    val place = state.optString("place")
    val narrow = size.width < 230f
    val firstLine = maxOf(46f, 42f * text)
    val placeLine = 21f * text
    // The place to read from needs room under the first line.
    val tall = size.height >= 2 * 14f + firstLine + 12f + 2 * 9f + placeLine
    if (place.isEmpty() && size.height >= 78f + 48f * text) return message(context, content)
    val layout =
        when {
          narrow && size.height >= 92f + 38f * text -> R.layout.widget_square
          tall && !narrow && place.isNotEmpty() -> R.layout.widget_card
          else -> R.layout.widget_row
        }
    val views = views(context, content, layout)
    val card = layout == R.layout.widget_card
    val row = !card && state.has("row")
    views.setTextViewText(
        R.id.widget_title,
        state.optString(if (row) "row" else "title").ifEmpty { context.getString(R.string.widget_open_app) },
    )
    val detail = state.optString(if (!row) "detail" else if (narrow) "title" else "rowDetail")
    views.setTextViewText(R.id.widget_detail, detail)
    views.show(R.id.widget_detail, detail.isNotEmpty())

    val square = layout == R.layout.widget_square
    views.ring(context, state, dp = if (square) 50f else 46f, visible = square || !narrow)

    val day = state.optInt("day")
    val open = state.optString("tick") == "mark"
    views.show(R.id.widget_tick, state.has("tick"))
    if (state.has("tick")) {
      views.setImageViewResource(R.id.widget_tick, if (open) R.drawable.widget_tick else R.drawable.widget_ticked)
      views.setContentDescription(R.id.widget_tick, if (open) content.markLabel else content.undoLabel)
      views.setOnClickPendingIntent(
          R.id.widget_tick,
          WidgetTapReceiver.tap(context, Uri.parse("thirtyjuz://${if (open) "mark" else "undo"}?day=$day")),
      )
    }

    val read = open(context, "thirtyjuz://read?day=$day".takeIf { open })
    if (!card) {
      views.setOnClickPendingIntent(android.R.id.background, read)
      return views
    }
    views.setTextViewText(R.id.widget_place, place)
    views.setOnClickPendingIntent(R.id.widget_read, read)
    val ayah =
        WidgetArt.ayah(
            context,
            state.optString("ayah"),
            width = size.width - 2 * 14f - 2 * 14f,
            height = size.height - 2 * 14f - firstLine - 12f - 2 * 9f - placeLine,
        )
    views.show(R.id.widget_ayah, ayah != null)
    if (ayah != null) views.setImageViewBitmap(R.id.widget_ayah, ayah)
    return views
  }
}

/** The day's sittings, each to tick, and Al-Kahf on Fridays. */
class SittingsWidgetProvider : KhatmahWidget() {
  override val usual = SizeF(320f, 290f)

  override fun build(context: Context, content: WidgetContent, size: SizeF): RemoteViews {
    val state = content.state
    val rows = content.rows()
    if (rows.isEmpty()) return message(context, content)
    val views = views(context, content, R.layout.widget_sittings)
    views.setTextViewText(
        R.id.widget_title,
        state.optString("title").ifEmpty { context.getString(R.string.widget_open_app) },
    )
    views.setTextViewText(R.id.widget_detail, state.optString("detail"))

    // Where not all fit, those still to read come first.
    val text = context.resources.configuration.fontScale
    val fit = ((size.height - 22f - 29f * text) / (5f + 37.5f * text)).toInt().coerceAtLeast(1)
    val left = rows.filter { !it.done }.take(fit)
    val shown = left + rows.filter { it.done }.takeLast(fit - left.size)
    views.removeAllViews(R.id.widget_rows)
    rows.filter(shown::contains).forEach { row ->
      views.addView(
          R.id.widget_rows,
          RemoteViews(context.packageName, R.layout.widget_sitting).apply {
            setImageViewResource(R.id.widget_tick, if (row.done) R.drawable.widget_ticked else R.drawable.widget_tick)
            setTextViewText(R.id.widget_title, row.label)
            setTextColor(R.id.widget_title, context, if (row.done) R.color.widget_muted else R.color.widget_title)
            setTextViewText(R.id.widget_detail, row.detail)
            setTextViewText(R.id.widget_pages, row.pages)
            show(R.id.widget_pages, size.width >= 210f)
            setContentDescription(R.id.widget_tick, if (row.done) content.undoLabel else content.markLabel)
            setOnClickPendingIntent(R.id.widget_row, WidgetTapReceiver.tap(context, row.tap))
            setOnClickPendingIntent(R.id.widget_pages, open(context, row.read.takeIf { !row.done }))
          },
      )
    }
    return views
  }

  private fun RemoteViews.setTextColor(id: Int, context: Context, color: Int) =
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) setColor(id, "setTextColor", color)
      else setTextColor(id, context.getColor(color))
}

/** The days with reading over the last weeks. */
class MapWidgetProvider : KhatmahWidget() {
  override val usual = SizeF(320f, 170f)

  override fun build(context: Context, content: WidgetContent, size: SizeF): RemoteViews {
    val views = views(context, content, R.layout.widget_map)
    views.setTextViewText(R.id.widget_title, content.mapTitle.ifEmpty { context.getString(R.string.widget_map_name) })
    val text = context.resources.configuration.fontScale
    val map = WidgetArt.map(context, content, size.width - 2 * 16f, size.height - 2 * 14f - 6f - 23f * text)
    views.setImageViewBitmap(R.id.widget_map_days, map.days)
    views.setImageViewBitmap(R.id.widget_map_read, map.read)
    return views
  }
}

/** A tick on a widget: shown at once, then handed to the app to save. Also the change of day. */
class WidgetTapReceiver : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent) {
    val uri = intent.data
    if (intent.action == TAP && uri != null) {
      WidgetContent.load(context).apply {
        apply(uri)
        save(context)
      }
    }
    KhatmahWidget.redraw(context)
    if (intent.action == TAP && uri != null) HomeWidgetBackgroundIntent.getBroadcast(context, uri).send()
  }

  companion object {
    private const val TAP = "com.hshehabu.thirtyjuz.action.WIDGET_TAP"
    private const val NEW_DAY = "com.hshehabu.thirtyjuz.action.WIDGET_NEW_DAY"

    fun tap(context: Context, uri: Uri): PendingIntent = pending(context, TAP, uri)

    private fun pending(context: Context, action: String, uri: Uri?): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, WidgetTapReceiver::class.java).setAction(action).setData(uri),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

    /** The next day's reading, when the phone is next awake after midnight. */
    fun redrawAtMidnight(context: Context) {
      if (!KhatmahWidget.anyPlaced(context)) return
      val midnight = LocalDate.now().plusDays(1).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
      context
          .getSystemService(AlarmManager::class.java)
          .set(AlarmManager.RTC, midnight + 1000, pending(context, NEW_DAY, null))
    }
  }
}
