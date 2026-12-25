package com.hshehabu.thirtyjuz

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import android.util.SizeF
import android.view.View
import android.widget.FrameLayout
import java.io.File
import java.time.LocalDate
import org.json.JSONArray

/**
 * Only in the test copy: draws the widgets into pictures, without a home screen. Reads shots.json
 * from the app's own folder on the shared storage and leaves the pictures next to it.
 *
 * adb shell am broadcast -n com.hshehabu.thirtyjuz.test/com.hshehabu.thirtyjuz.WidgetShots
 *
 * With --es tap 'thirtyjuz://mark?day=1' it is a tap on a widget instead.
 */
class WidgetShots : BroadcastReceiver() {
  override fun onReceive(context: Context, intent: Intent) {
    intent.getStringExtra("tap")?.let {
      WidgetTapReceiver.tap(context, Uri.parse(it)).send()
      return
    }
    val folder = context.getExternalFilesDir(null) ?: return
    val shots = JSONArray(File(folder, "shots.json").readText())
    for (i in 0 until shots.length()) {
      val shot = shots.getJSONObject(i)
      val look =
          Configuration(context.resources.configuration).apply {
            uiMode =
                (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or
                    if (shot.optBoolean("night")) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
            fontScale = shot.optDouble("text", 1.0).toFloat()
          }
      val themed = context.createConfigurationContext(look)
      val widget =
          when (shot.getString("widget")) {
            "today" -> KhatmahWidgetProvider()
            "sittings" -> SittingsWidgetProvider()
            else -> MapWidgetProvider()
          }
      val size = SizeF(shot.getDouble("w").toFloat(), shot.getDouble("h").toFloat())
      val content = WidgetContent(shot.optString("payload"), LocalDate.parse(shot.getString("date")))
      shot.optJSONArray("taps")?.let { taps ->
        for (t in 0 until taps.length()) content.apply(Uri.parse(taps.getString(t)))
      }
      val density = themed.resources.displayMetrics.density
      val width = (size.width * density).toInt()
      val height = (size.height * density).toInt()
      val view = widget.build(themed, content, size).apply(themed, FrameLayout(themed))
      view.measure(
          View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
          View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY),
      )
      view.layout(0, 0, width, height)
      val picture = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
      view.draw(Canvas(picture))
      File(folder, "${shot.getString("name")}.png").outputStream().use {
        picture.compress(Bitmap.CompressFormat.PNG, 100, it)
      }
    }
    File(folder, "done").writeText("${shots.length()}")
  }
}
