package com.maxkendall.cadence

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.net.Uri
import android.view.View
import android.widget.RemoteViews
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZonedDateTime

class TodayWidget : JournalWidgets()
class GridWidget : JournalWidgets()

open class JournalWidgets : AppWidgetProvider() {
    companion object {
        internal const val TOGGLE = "com.maxkendall.cadence.TOGGLE"
        private const val ROLLOVER = "com.maxkendall.cadence.ROLLOVER"
        private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        private val providers = listOf(TodayWidget::class.java, GridWidget::class.java, ChecklistWidget::class.java)
        private fun prefs(c: Context) = c.getSharedPreferences("cadence", Context.MODE_PRIVATE)
        fun read(c: Context): String? = prefs(c).getString("journal", null)

        fun write(c: Context, value: String) {
            prefs(c).edit().putString("journal", value).apply()
            refresh(c)
        }

        private fun refresh(c: Context) {
            val manager = AppWidgetManager.getInstance(c)
            for (type in providers) {
                val ids = manager.getAppWidgetIds(ComponentName(c, type))
                if (ids.isNotEmpty()) render(c, manager, ids, type)
            }
            scheduleRollover(c)
        }

        private fun dayStart(root: JSONObject): LocalTime {
            val minutes = root.optInt("dayStartMinutes", 240).takeIf { it in 0 until 1440 } ?: 240
            return LocalTime.of(minutes / 60, minutes % 60)
        }

        internal fun habitDay(root: JSONObject, now: ZonedDateTime = ZonedDateTime.now()): LocalDate {
            val date = now.toLocalDate()
            return if (now.toLocalTime() < dayStart(root)) date.minusDays(1) else date
        }

        private fun scheduleRollover(c: Context) {
            val manager = AppWidgetManager.getInstance(c)
            val intent = Intent(c, TodayWidget::class.java).setAction(ROLLOVER)
            val pending = PendingIntent.getBroadcast(c, 0, intent, FLAGS)
            val alarms = c.getSystemService(AlarmManager::class.java) ?: return
            val raw = read(c)
            if (raw == null || providers.none { manager.getAppWidgetIds(ComponentName(c, it)).isNotEmpty() }) {
                alarms.cancel(pending)
                return
            }
            val now = ZonedDateTime.now()
            val start = dayStart(JSONObject(raw))
            var next = now.toLocalDate().atTime(start).atZone(now.zone)
            if (!next.isAfter(now)) next = next.toLocalDate().plusDays(1).atTime(start).atZone(now.zone)
            alarms.set(AlarmManager.RTC, next.toInstant().toEpochMilli(), pending)
        }

        private fun JSONArray.items() = (0 until length()).map { getJSONObject(it) }
        private fun JSONObject.dates() = getJSONArray("log").let { a ->
            (0 until a.length()).map { a.getString(it) }.toSet()
        }

        private fun toggle(c: Context, h: JSONObject): PendingIntent {
            val intent = Intent(c, TodayWidget::class.java).setAction(TOGGLE)
                .setData(Uri.parse("cadence://check/" + Uri.encode(h.getString("id"))))
            return PendingIntent.getBroadcast(c, 0, intent, FLAGS)
        }

        private fun render(c: Context, manager: AppWidgetManager, ids: IntArray, type: Class<*>) {
            if (type == ChecklistWidget::class.java) {
                ChecklistWidget.update(c, manager, ids)
                return
            }
            val single = type == GridWidget::class.java
            val root = JSONObject(read(c) ?: "{}")
            val all = root.optJSONArray("habits")?.items().orEmpty()
            val day = habitDay(root)
            val today = day.toString()
            val weekday = day.dayOfWeek.value
            val due = all.filter { habit ->
                val days = habit.getJSONArray("days")
                today in habit.dates() || (habit.getString("start") <= today &&
                    (0 until days.length()).any { days.getInt(it) == weekday })
            }
            fun color(h: JSONObject) = root.getJSONArray("palette").getLong(h.getInt("color")).toInt()
            val views = RemoteViews(c.packageName, R.layout.habit_widget)
            views.setOnClickPendingIntent(R.id.base, PendingIntent.getActivity(c, 0,
                Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), FLAGS))
            val focus = all.find { it.getString("id") == root.optString("featured") }
            val rows = listOf(R.id.item0, R.id.item1, R.id.item2)
            for (row in rows) views.setViewVisibility(row, View.GONE)
            views.setViewVisibility(R.id.heat, View.GONE)
            if (single && focus != null) {
                val log = focus.dates()
                views.setTextViewText(R.id.title, focus.getString("name"))
                views.setTextViewText(R.id.score, if (today in log) "✓" else "＋")
                views.setTextColor(R.id.score, color(focus))
                views.setOnClickPendingIntent(R.id.score, toggle(c, focus))
                val image = Bitmap.createBitmap(432,168,Bitmap.Config.ARGB_8888)
                val canvas = Canvas(image)
                val brush = Paint(Paint.ANTI_ALIAS_FLAG)
                val first = day.minusDays((weekday - 1 + 17 * 7).toLong())
                for (index in 0 until 126) {
                    val x = index / 7 * 24f
                    val y = index % 7 * 24f
                    brush.color = if (first.plusDays(index.toLong()).toString() in log) color(focus) else 0xff363541.toInt()
                    canvas.drawRoundRect(x,y,x+19,y+19,4f,4f,brush)
                }
                views.setViewVisibility(R.id.heat, View.VISIBLE)
                views.setImageViewBitmap(R.id.heat,image)
            } else if (!single && due.isNotEmpty()) {
                views.setTextViewText(R.id.title, "Today")
                views.setTextViewText(R.id.score, "${due.count { today in it.dates() }} / ${due.size}")
                due.take(3).forEachIndexed { i, h ->
                    val mark = if (today in h.dates()) "✓" else "○"
                    views.setViewVisibility(rows[i], View.VISIBLE)
                    views.setTextViewText(rows[i], "$mark   ${h.getString("name")}")
                    views.setTextColor(rows[i], color(h))
                    views.setOnClickPendingIntent(rows[i], toggle(c, h))
                }
            } else {
                views.setTextViewText(R.id.title, if (all.isEmpty()) "Open Cadence to start" else "No habits due")
                views.setTextViewText(R.id.score, "")
                views.setOnClickPendingIntent(R.id.score, null)
            }
            manager.updateAppWidget(ids, views)
        }
    }
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        render(context, manager, ids, javaClass)
        scheduleRollover(context)
    }
    override fun onDisabled(context: Context) {
        scheduleRollover(context)
    }
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            TOGGLE -> {
                val root = JSONObject(read(context) ?: return)
                val id = if (this is ChecklistWidget) {
                    intent.getStringExtra("habitId") ?: return
                } else intent.data?.lastPathSegment ?: return
                val habit = root.getJSONArray("habits").items().find {
                    it.getString("id") == id
                } ?: return
                val log = habit.dates().toMutableSet()
                val day = habitDay(root).toString()
                if (!log.remove(day)) {
                    log.add(day)
                    if (day < habit.getString("start")) habit.put("start", day)
                }
                habit.put("log", JSONArray(log))
                write(context,root.toString())
            }
            ROLLOVER, Intent.ACTION_DATE_CHANGED, Intent.ACTION_TIMEZONE_CHANGED,
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED -> refresh(context)
            else -> super.onReceive(context, intent)
        }
    }
}
