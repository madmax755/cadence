package com.maxkendall.cadence

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.os.Build
import android.widget.RemoteViews
import android.widget.RemoteViewsService
import org.json.JSONObject

private data class ChecklistRow(val id: String, val name: String, val tint: Int, val done: Boolean) {
    fun views(context: Context, marks: MutableMap<Pair<Int, Boolean?>, Bitmap> = mutableMapOf()): RemoteViews {
        val row = RemoteViews(context.packageName, R.layout.checklist_row)
        row.setTextViewText(R.id.list_name, name)
        row.setContentDescription(R.id.checklist_row, if (done) "Undo $name" else "Check in $name")
        row.setImageViewBitmap(R.id.list_dot, marks.getOrPut(tint to null) { mark(dot = true) })
        row.setImageViewBitmap(R.id.list_check, marks.getOrPut(tint to done) { mark(dot = false) })
        // The stable ID survives a reorder between rendering and tapping.
        row.setOnClickFillInIntent(R.id.checklist_row, Intent().putExtra("habitId", id))
        return row
    }

    private fun mark(dot: Boolean): Bitmap {
        val image = Bitmap.createBitmap(48, 48, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(image)
        val brush = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = tint }
        if (!dot && !done) {
            brush.style = Paint.Style.STROKE
            brush.strokeWidth = 4f
        }
        canvas.drawRoundRect(2f, 2f, 46f, 46f, 12f, 12f, brush)
        if (!dot && done) {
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

private fun readRows(context: Context): List<ChecklistRow> {
    val root = JSONObject(JournalWidgets.read(context) ?: return emptyList())
    val habits = root.getJSONArray("habits")
    val palette = root.getJSONArray("palette")
    val today = JournalWidgets.date()
    val rows = (0 until habits.length()).map { index ->
        val habit = habits.getJSONObject(index)
        val log = habit.getJSONArray("log")
        ChecklistRow(habit.getString("id"), habit.getString("name"),
            palette.getLong(habit.getInt("color")).toInt(),
            (0 until log.length()).any { log.getString(it) == today })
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
    companion object {
        @Suppress("DEPRECATION")
        fun update(context: Context, manager: AppWidgetManager, ids: IntArray) {
            val rows = readRows(context)
            val views = RemoteViews(context.packageName, R.layout.checklist_widget)
            val open = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            views.setOnClickPendingIntent(R.id.list_header, open)
            views.setOnClickPendingIntent(R.id.list_empty, open)
            views.setTextViewText(R.id.list_score, "${rows.count { it.done }} / ${rows.size}")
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
                // Reuse the same bitmaps across rows to keep collection updates compact.
                val marks = mutableMapOf<Pair<Int, Boolean?>, Bitmap>()
                rows.forEachIndexed { index, row -> items.addItem(index.toLong(), row.views(context, marks)) }
                views.setRemoteAdapter(R.id.checklist_rows, items.build())
            } else {
                views.setRemoteAdapter(R.id.checklist_rows, Intent(context, ChecklistService::class.java))
            }
            manager.updateAppWidget(ids, views)
            if (Build.VERSION.SDK_INT < 31) {
                manager.notifyAppWidgetViewDataChanged(ids, R.id.checklist_rows)
            }
        }
    }
}

// Older launchers request each list item through a RemoteViewsFactory.
class ChecklistService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory {
        val context = applicationContext
        return object : RemoteViewsFactory {
            private var rows = emptyList<ChecklistRow>()
            override fun onCreate() { onDataSetChanged() }
            override fun onDataSetChanged() { rows = readRows(context) }
            override fun onDestroy() { rows = emptyList() }
            override fun getCount() = rows.size
            override fun getViewAt(position: Int) = rows.getOrNull(position)?.views(context)
            override fun getLoadingView(): RemoteViews? = null
            override fun getViewTypeCount() = 1
            override fun getItemId(position: Int) = position.toLong()
            override fun hasStableIds() = false
        }
    }
}
