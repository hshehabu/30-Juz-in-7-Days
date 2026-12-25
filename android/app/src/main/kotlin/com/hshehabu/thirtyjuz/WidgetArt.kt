package com.hshehabu.thirtyjuz

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import java.time.LocalDate

/**
 * What a widget's own views can't show: the mushaf's script, round ends, many small squares. Only
 * shapes, without a color: the layouts tint them, so they follow the phone's light and dark.
 */
object WidgetArt {
  private var hafs: Typeface? = null

  private fun Context.px(dp: Float) = dp * resources.displayMetrics.density

  private fun shape(width: Float, height: Float, draw: Canvas.() -> Unit): Bitmap =
      Bitmap.createBitmap(maxOf(width.toInt(), 1), maxOf(height.toInt(), 1), Bitmap.Config.ALPHA_8).also { Canvas(it).draw() }

  /** A ring of [dp], [part] of it from the top. */
  fun ring(context: Context, dp: Float, part: Float): Bitmap {
    val size = context.px(dp)
    val stroke = context.px(4.5f)
    val paint =
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
          style = Paint.Style.STROKE
          strokeWidth = stroke
          strokeCap = Paint.Cap.ROUND
        }
    val edge = stroke / 2 + 1
    return shape(size, size) { if (part > 0) drawArc(RectF(edge, edge, size - edge, size - edge), -90f, 360f * part, false, paint) }
  }

  /** As many of [words] as fit [width] and [height], or null when not even a line does. */
  fun ayah(context: Context, words: String, width: Float, height: Float): Bitmap? {
    if (words.isEmpty()) return null
    val font =
        hafs
            ?: try {
              Typeface.createFromAsset(context.assets, "flutter_assets/assets/fonts/UthmanicHafs.ttf").also { hafs = it }
            } catch (e: Exception) {
              return null
            }
    val paint =
        TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
          typeface = font
          textSize = context.px(23f)
        }
    fun lay(text: String) =
        StaticLayout.Builder.obtain(text, 0, text.length, paint, context.px(width).toInt().coerceAtLeast(1))
            .setTextDirection(TextDirectionHeuristics.RTL)
            .setAlignment(Layout.Alignment.ALIGN_NORMAL)
            .build()
    val all = words.split(' ')
    val space = context.px(height)
    var count = all.size
    var layout = lay(words)
    while (count > 1 && layout.height > space) {
      count--
      layout = lay(all.take(count).joinToString(" "))
    }
    if (layout.height > space) return null
    return shape(layout.width.toFloat(), layout.height.toFloat()) { layout.draw(this) }
  }

  class Map(val days: Bitmap, val read: Bitmap)

  /** Weeks side by side up to this one, from Sunday down, as many as fit. */
  fun map(context: Context, content: WidgetContent, width: Float, height: Float): Map {
    val gap = 3.5f
    val cell = ((height + gap) / 7 - gap).coerceIn(6f, 17f)
    val weeks = ((width + gap) / (cell + gap)).toInt().coerceIn(1, 27)
    val sunday = content.today.minusDays((content.today.dayOfWeek.value % 7).toLong())
    val w = context.px(weeks * (cell + gap) - gap)
    val h = context.px(7 * (cell + gap) - gap)
    val size = context.px(cell)
    val step = context.px(cell + gap)
    val round = size * 0.28f
    fun draw(square: Canvas.(LocalDate, RectF) -> Unit) =
        shape(w, h) {
          for (week in 0 until weeks) for (day in 0 until 7) {
            val date = sunday.minusWeeks((weeks - 1 - week).toLong()).plusDays(day.toLong())
            if (date > content.today) continue
            // The newest week is where the language's lines end.
            val left = step * if (content.rtl) weeks - 1 - week else week
            square(date, RectF(left, step * day, left + size, step * day + size))
          }
        }
    val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    val line =
        Paint(Paint.ANTI_ALIAS_FLAG).apply {
          style = Paint.Style.STROKE
          strokeWidth = context.px(1.5f)
        }
    return Map(
        days = draw { date, box -> if (content.level(date) == 0) drawRoundRect(box, round, round, fill) },
        read =
            draw { date, box ->
              val level = content.level(date)
              if (level > 0) {
                fill.alpha = intArrayOf(80, 135, 195, 255)[level - 1]
                drawRoundRect(box, round, round, fill)
              }
              if (date == content.today && level < 4) {
                val edge = line.strokeWidth / 2
                drawRoundRect(RectF(box).apply { inset(edge, edge) }, round, round, line)
              }
            },
    )
  }
}
