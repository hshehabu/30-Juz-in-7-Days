package com.hshehabu.thirtyjuz

import android.content.Context
import android.net.Uri
import es.antonborri.home_widget.HomeWidgetPlugin
import java.time.DayOfWeek
import java.time.LocalDate
import org.json.JSONArray
import org.json.JSONObject

/**
 * What the app wrote for the widgets (home_widget_service.dart) and, of it, what is for [today].
 * Each date has its states in the order ticking goes through them, so a tick shows at once and the
 * day changes at midnight, both without the app running.
 */
class WidgetContent(raw: String?, val today: LocalDate = LocalDate.now()) {
  private val root =
      try {
        JSONObject(raw ?: "{}")
      } catch (e: Exception) {
        JSONObject()
      }

  private val day = today.toString()
  private val section: JSONObject?

  /** Written by an older version, or not as far as today: the app should write it again. */
  val isStale: Boolean

  init {
    val dates = root.optJSONObject("dates") ?: JSONObject()
    val start = root.optString("start")
    val inside = start.isNotEmpty() && day >= start && day <= root.optString("end")
    isStale = root.length() > 0 && (root.optInt("v") < 2 || (inside && !dates.has(day)))
    section =
        when {
          root.optInt("v") < 2 -> null
          inside -> dates.optJSONObject(day) ?: dates.keys().asSequence().maxOrNull()?.let(dates::optJSONObject)
          start.isNotEmpty() && day < start -> root.optJSONObject("before")
          else -> root.optJSONObject("after")
        }
  }

  val rtl: Boolean = root.optBoolean("rtl")
  val markLabel: String = root.optString("mark")
  val undoLabel: String = root.optString("undo")

  private val states: JSONArray?
    get() = section?.optJSONArray("states")

  private var at: Int
    get() = (section?.optInt("at") ?: 0).coerceIn(0, maxOf((states?.length() ?: 1) - 1, 0))
    set(value) {
      section?.put("at", value.coerceIn(0, maxOf((states?.length() ?: 1) - 1, 0)))
    }

  /** What to show for today; empty before the app was first opened. */
  val state: JSONObject
    get() = states?.optJSONObject(at) ?: JSONObject()

  /** Friday's Al-Kahf, when it is a reading of its own today. */
  val kahf: JSONObject?
    get() =
        root.optJSONObject("kahf")?.takeIf {
          today.dayOfWeek == DayOfWeek.FRIDAY && !it.optJSONArray("skip").strings().contains(day)
        }

  /** Today's sittings, Al-Kahf first. */
  fun rows(): List<Row> = buildList {
    kahf?.let {
      add(
          Row(
              label = it.optString("label"),
              detail = it.optJSONObject("left")?.optString(day).orEmpty().ifEmpty { it.optString("detail") },
              pages = it.optString("pages"),
              done = it.optString("doneOn") == day,
              read = "thirtyjuz://read?day=0",
              toggle = { read -> "thirtyjuz://kahf?date=$day&read=$read" },
          )
      )
    }
    val number = state.optInt("day")
    state.optJSONArray("rows").objects().forEach {
      val part = it.optInt("part")
      add(
          Row(
              label = it.optString("label"),
              detail = it.optString("detail"),
              pages = it.optString("pages"),
              done = it.optBoolean("done"),
              read = "thirtyjuz://read?day=$number",
              toggle = { read ->
                if (part >= 0) "thirtyjuz://sitting?day=$number&part=$part&read=$read"
                else "thirtyjuz://${if (read == 1) "mark" else "undo"}?day=$number"
              },
          )
      )
    }
  }

  class Row(
      val label: String,
      val detail: String,
      val pages: String,
      val done: Boolean,
      val read: String,
      private val toggle: (Int) -> String,
  ) {
    val tap: Uri
      get() = Uri.parse(toggle(if (done) 0 else 1))
  }

  val mapTitle: String
    get() {
      val map = root.optJSONObject("map") ?: return ""
      return map.optJSONObject("months")?.optString(day.substring(0, 7)).orEmpty().ifEmpty { map.optString("title") }
    }

  /** From 0, nothing read on [date], to 4. */
  fun level(date: LocalDate): Int = root.optJSONObject("map")?.optJSONObject("days")?.optInt(date.toString()) ?: 0

  /** Shows a tap right away; the app then saves it and writes everything again. */
  fun apply(uri: Uri) {
    val read = uri.getQueryParameter("read") == "1"
    if (uri.host == "kahf") {
      root.optJSONObject("kahf")?.put("doneOn", if (read) day else "")
      return
    }
    // From a widget drawn before the day changed.
    if (uri.getQueryParameter("day")?.toIntOrNull() != state.optInt("day")) return
    val open = state.optString("tick") == "mark"
    when (uri.host) {
      "mark" -> if (open) at++
      "undo" -> if (!open) at--
      "sitting" -> {
        val part = uri.getQueryParameter("part")?.toIntOrNull() ?: return
        if (!open && !read) {
          at--
          state.optJSONArray("rows").objects().forEach { it.put("done", it.optInt("part") != part) }
          return
        }
        val rows = state.optJSONArray("rows").objects()
        rows.firstOrNull { it.optInt("part") == part }?.put("done", read)
        if (open && rows.all { it.optBoolean("done") }) at++
      }
    }
  }

  fun save(context: Context) {
    HomeWidgetPlugin.getData(context).edit().putString(KEY, root.toString()).apply()
  }

  companion object {
    private const val KEY = "khatmah_widget"

    fun load(context: Context) = WidgetContent(HomeWidgetPlugin.getData(context).getString(KEY, null))
  }
}

private fun JSONArray?.strings(): List<String> = List(this?.length() ?: 0) { this!!.optString(it) }

private fun JSONArray?.objects(): List<JSONObject> = List(this?.length() ?: 0) { this!!.optJSONObject(it) ?: JSONObject() }
