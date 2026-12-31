package com.maxkendall.cadence

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import org.json.JSONObject
import java.time.LocalDate

// Code points in lib/style.dart order, checked by checklist_test.dart.
private val glyphs = intArrayOf(
    58297, 57439, 57525, 58273, 58068, 58774,
    58078, 57630, 57586, 57634, 57810, 58190,
    58310, 57494, 57720, 57598, 57728, 57824,
    57835, 57554, 58049, 58301, 58200, 57811,
    57400, 57860, 57805, 58102, 58019, 58309
)

private data class ChecklistRow(
    val id: String, val name: String, val tint: Int, val icon: Int, val log: Set<String>
)

private class RowRenderer(private val context: Context, widthDp: Int, day: LocalDate) {
    private val font = Typeface.createFromAsset(context.assets,
        "flutter_assets/packages/lucide_icons_flutter/assets/lucide.ttf")
    private val icons = mutableMapOf<Pair<Int, Int>, Bitmap>()
    private val marks = mutableMapOf<Pair<Int, Boolean>, Bitmap>()
    val today = day.toString()
    // Subtract side padding, icon, checkbox and gutters. A day is 9dp plus a 2dp gap.
    private val count = ((widthDp - 78 + 2) / 11).coerceAtLeast(1)
    private val days = List(count) { day.minusDays((count - it).toLong()).toString() }

    fun views(habit: ChecklistRow): RemoteViews {
        val row = RemoteViews(context.packageName, R.layout.checklist_row)
        val done = today in habit.log
        row.setContentDescription(R.id.checklist_row,
            if (done) "Undo ${habit.name}" else "Check in ${habit.name}")
        row.setImageViewBitmap(R.id.list_icon, icons.getOrPut(habit.icon to habit.tint) { icon(habit) })
        row.setImageViewBitmap(R.id.list_history, history(habit))
        row.setImageViewBitmap(R.id.list_check, marks.getOrPut(habit.tint to done) { mark(habit.tint, done) })
        // The stable ID survives a reorder between rendering and tapping.
        row.setOnClickFillInIntent(R.id.checklist_row, Intent().putExtra("habitId", habit.id))
        return row
    }

    private fun icon(habit: ChecklistRow): Bitmap {
        val image = Bitmap.createBitmap(54, 54, Bitmap.Config.ARGB_8888)
        val brush = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            typeface = font
            textAlign = Paint.Align.CENTER
            textSize = 54f
            color = habit.tint
        }
        val glyph = glyphs.getOrElse(habit.icon) { glyphs.first() }.toChar()
        Canvas(image).drawText(glyph.toString(), 27f, 27f - (brush.ascent() + brush.descent()) / 2, brush)
        return image
    }

    private fun history(habit: ChecklistRow): Bitmap {
        val image = Bitmap.createBitmap(days.size * 11 - 2, 9, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image)
        val brush = Paint(Paint.ANTI_ALIAS_FLAG)
        days.forEachIndexed { i, day ->
            brush.color = if (day in habit.log) habit.tint else 0xff383740.toInt()
            val x = i * 11f
            canvas.drawRoundRect(x, 0f, x + 9f, 9f, 2f, 2f, brush)
        }
        return image
    }

    private fun mark(tint: Int, done: Boolean): Bitmap {
        val image = Bitmap.createBitmap(48, 48, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image)
        val brush = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = tint }
        if (!done) {
            brush.style = Paint.Style.STROKE
            brush.strokeWidth = 4f
        }
        canvas.drawRoundRect(2f, 2f, 46f, 46f, 12f, 12f, brush)
        if (done) {
            brush.color = 0xff0e0e13.toInt()
            brush.style = Paint.Style.STROKE
            brush.strokeWidth = 5f
            brush.strokeCap = Paint.Cap.ROUND
            brush.strokeJoin = Paint.Join.ROUND
            canvas.drawPath(Path().apply {
                moveTo(12f, 24f)
                lineTo(20f, 32f)
                lineTo(36f, 16f)
            }, brush)
        }
        return image
    }
}

private fun readRows(root: JSONObject): List<ChecklistRow> {
    val habits = root.optJSONArray("habits") ?: return emptyList()
    val palette = root.getJSONArray("palette")
    val rows = (0 until habits.length()).map { index ->
        val habit = habits.getJSONObject(index)
        val log = habit.getJSONArray("log")
        ChecklistRow(habit.getString("id"), habit.getString("name"),
            palette.getLong(habit.getInt("color")).toInt(),
            habit.optInt("icon"), (0 until log.length()).map { log.getString(it) }.toSet())
    }
    // Journals created before the checklist default to all active habits.
    val order = root.optJSONArray("checklist") ?: return rows
    val byId = rows.associateBy { it.id }
    return (0 until order.length()).mapNotNull { index ->
        val item = order.getJSONObject(index)
        if (item.getBoolean("included")) byId[item.getString("id")] else null
    }
}

class ChecklistWidget : JournalWidgets() {
    override fun onAppWidgetOptionsChanged(
        context: Context, manager: AppWidgetManager, appWidgetId: Int, newOptions: Bundle
    ) {
        update(context, manager, intArrayOf(appWidgetId))
    }

    companion object {
        @Suppress("DEPRECATION")
        fun update(context: Context, manager: AppWidgetManager, ids: IntArray) {
            val root = JSONObject(JournalWidgets.read(context) ?: "{}")
            val rows = readRows(root)
            val day = JournalWidgets.habitDay(root)
            ids.forEach { id ->
                val options = manager.getAppWidgetOptions(id)
                val portrait = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
                    .takeIf { it > 0 } ?: 300
                val landscape = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH)
                val normal = layout(context, rows, portrait, day)
                val views = if (landscape > portrait) {
                    RemoteViews(layout(context, rows, landscape, day), normal)
                } else normal
                manager.updateAppWidget(id, views)
            }
            if (Build.VERSION.SDK_INT < 31) {
                manager.notifyAppWidgetViewDataChanged(ids, R.id.checklist_rows)
            }
        }

        @Suppress("DEPRECATION")
        private fun layout(context: Context, rows: List<ChecklistRow>, width: Int, day: LocalDate): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.checklist_widget)
            val renderer = RowRenderer(context, width, day)
            val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            views.setOnClickPendingIntent(R.id.list_header, open)
            views.setOnClickPendingIntent(R.id.list_empty, open)
            views.setTextViewText(R.id.list_score, "${rows.count { renderer.today in it.log }} / ${rows.size}")
            views.setEmptyView(R.id.checklist_rows, R.id.list_empty)
            // Collection rows require a mutable template to fill in the habit ID.
            // Keep both the action and the non-exported receiver fixed.
            val mutable = if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0
            val template = PendingIntent.getBroadcast(context, 0,
                Intent(context, ChecklistWidget::class.java).setAction(JournalWidgets.TOGGLE),
                PendingIntent.FLAG_UPDATE_CURRENT or mutable)
            views.setPendingIntentTemplate(R.id.checklist_rows, template)

            if (Build.VERSION.SDK_INT >= 31) {
                val items = RemoteViews.RemoteCollectionItems.Builder().setViewTypeCount(1)
                rows.forEachIndexed { index, row -> items.addItem(index.toLong(), renderer.views(row)) }
                views.setRemoteAdapter(R.id.checklist_rows, items.build())
            } else {
                // Extras alone do not distinguish adapter instances in older launchers.
                val intent = Intent(context, ChecklistService::class.java)
                    .setData(Uri.parse("cadence://checklist/$width"))
                views.setRemoteAdapter(R.id.checklist_rows, intent)
            }
            return views
        }
    }
}

// Older launchers request each list item through a RemoteViewsFactory.
class ChecklistService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory {
        val context = applicationContext
        val width = intent.data?.lastPathSegment?.toIntOrNull() ?: 300
        return object : RemoteViewsFactory {
            private lateinit var renderer: RowRenderer
            private var rows = emptyList<ChecklistRow>()
            override fun onCreate() { onDataSetChanged() }
            override fun onDataSetChanged() {
                val root = JSONObject(JournalWidgets.read(context) ?: "{}")
                renderer = RowRenderer(context, width, JournalWidgets.habitDay(root))
                rows = readRows(root)
            }
            override fun onDestroy() { rows = emptyList() }
            override fun getCount() = rows.size
            override fun getViewAt(position: Int) = rows.getOrNull(position)?.let(renderer::views)
            override fun getLoadingView(): RemoteViews? = null
            override fun getViewTypeCount() = 1
            override fun getItemId(position: Int) = position.toLong()
            override fun hasStableIds() = false
        }
    }
}
