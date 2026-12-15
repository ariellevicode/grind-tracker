package com.grindtracker.grind_tracker

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import kotlin.math.abs
import kotlin.math.min

/** The small home-screen widget (2 x 2). */
class GrindWidgetSmall : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, GrindWidget.render(context, medium = false))
    }
}

/** The medium home-screen widget (4 x 2): adds the last 7 days and the next task. */
class GrindWidgetMedium : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, GrindWidget.render(context, medium = true))
    }
}

/**
 * Draws both widgets from the data the app pushes (see lib/platform/home_widget.dart).
 * The app pushes when something changes; in between, the widget redraws every 30
 * minutes and works out the running timer's minutes and the status word itself.
 */
object GrindWidget {
    const val CHANNEL = "grind_tracker/widget"
    const val EXTRA_OPEN_TIMER = "grind_open_timer"
    private const val PREFS = "grind_widget"
    private const val KEY = "data"

    private val AMBER = Color.parseColor("#FFB000")
    private val GREEN = Color.parseColor("#6FCF7F")
    private val RED = Color.parseColor("#FF6B6B")
    private val GREY = Color.parseColor("#8A8A8A")
    private val BLUE = Color.parseColor("#6F9FCF")
    private val TRACK = Color.parseColor("#33FFFFFF")
    private val TEXT_DIM = Color.parseColor("#B3FFFFFF")

    fun save(context: Context, json: String) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, json).apply()
        val manager = AppWidgetManager.getInstance(context)
        for ((cls, medium) in listOf(GrindWidgetSmall::class.java to false, GrindWidgetMedium::class.java to true)) {
            val ids = manager.getAppWidgetIds(ComponentName(context, cls))
            if (ids.isEmpty()) continue
            val views = render(context, medium)
            for (id in ids) manager.updateAppWidget(id, views)
        }
    }

    /** What the widget shows right now. */
    data class Shown(
        val worked: Int,
        val required: Int,
        val status: String,
        val streak: Int,
        val balance: Int,
        val last7: List<String>,
        val nextTask: String?,
    )

    fun compute(d: JSONObject, now: Long): Shown? {
        val running = d.optBoolean("running")
        val snapshotAt = d.getLong("snapshotAt")
        var dayEnd = d.getLong("dayEnd")
        var dangerAt = d.getLong("dangerAt")
        var worked = d.getInt("workedMinutes")
        var required = d.getInt("requiredMinutes")
        var base: String? = d.optString("baseStatus").takeIf { !d.isNull("baseStatus") && it.isNotEmpty() }
        var streak = d.getInt("streak")
        var countsToday = d.optBoolean("streakCountsToday")
        val last7 = MutableList(7) { i -> d.getJSONArray("last7").optString(i, "none") }

        if (now >= dayEnd) {
            // The day ended since the app last pushed: move on to the next day.
            if (now >= d.getLong("nextDayEnd")) return null
            val workedThen = worked + if (running) ((dayEnd - snapshotAt) / 60000).toInt() else 0
            val reachedThen = base == null && required > 0 && workedThen >= required
            if (countsToday && reachedThen) streak++
            last7.removeAt(0)
            last7[5] = when {
                base != null -> "rest"
                required == 0 || reachedThen -> "productive"
                else -> "pending"
            }
            last7.add("today")
            worked = if (running) ((now - dayEnd) / 60000).toInt() else 0
            base = d.optString("nextBaseStatus").takeIf { !d.isNull("nextBaseStatus") && it.isNotEmpty() }
            // Any debt from the day that just ended shows once the app opens.
            required = if (base == null) d.getInt("nextGoalMinutes") else 0
            dangerAt = d.getLong("nextDangerAt")
            dayEnd = d.getLong("nextDayEnd")
            countsToday = base == null
        } else if (running) {
            worked += ((now - snapshotAt) / 60000).toInt()
        }

        val reached = required > 0 && worked >= required
        if (countsToday && reached) {
            streak++
            last7[6] = "productive"
        }
        val left = required - worked
        val status = when {
            base != null -> base
            required <= 0 || reached -> "done"
            now >= dangerAt || left > (dayEnd - now) / 60000 -> "at risk"
            else -> "on track"
        }
        return Shown(
            worked, required, status, streak, d.getInt("balanceMinutes"), last7,
            d.optString("nextTask").takeIf { !d.isNull("nextTask") && it.isNotEmpty() },
        )
    }

    fun render(context: Context, medium: Boolean): RemoteViews {
        val views = RemoteViews(context.packageName, if (medium) R.layout.widget_medium else R.layout.widget_small)
        views.setOnClickPendingIntent(R.id.widget_root, openTimerIntent(context))
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null)
        val v = try {
            raw?.let { compute(JSONObject(it), System.currentTimeMillis()) }
        } catch (e: Exception) {
            null
        }
        val density = context.resources.displayMetrics.density
        if (v == null) {
            views.setTextViewText(R.id.status, "open the app")
            views.setTextColor(R.id.status, GREY)
            views.setImageViewBitmap(R.id.ring, ring(density, 0f, GREY))
            return views
        }
        val color = when (v.status) {
            "done" -> GREEN
            "at risk" -> RED
            "rest day", "day off" -> GREY
            else -> AMBER
        }
        val fraction = if (v.required > 0) min(1f, v.worked.toFloat() / v.required) else 0f
        views.setImageViewBitmap(R.id.ring, ring(density, fraction, color))
        views.setTextViewText(R.id.worked, hm(v.worked))
        views.setTextViewText(R.id.goal, if (v.required > 0) "of ${hm(v.required)}" else "")
        views.setViewVisibility(R.id.goal, if (v.required > 0) View.VISIBLE else View.GONE)
        views.setTextViewText(R.id.status, v.status)
        views.setTextColor(R.id.status, color)
        views.setTextViewText(R.id.streak, v.streak.toString())
        views.setTextViewText(R.id.balance, signedHm(v.balance))
        views.setTextColor(R.id.balance, if (v.balance < 0) RED else Color.WHITE)
        if (medium) {
            views.setImageViewBitmap(R.id.days, squares(density, v.last7))
            views.setTextViewText(R.id.next_task, v.nextTask?.let { "Next: $it" } ?: "No task up next")
            views.setTextColor(R.id.next_task, TEXT_DIM)
        }
        return views
    }

    private fun openTimerIntent(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            putExtra(EXTRA_OPEN_TIMER, true)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        return PendingIntent.getActivity(
            context, 0, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun hm(minutes: Int): String {
        val m = abs(minutes)
        return if (m < 60) "${m}m" else if (m % 60 == 0) "${m / 60}h" else "${m / 60}h ${m % 60}m"
    }

    fun signedHm(minutes: Int): String = (if (minutes < 0) "-" else "+") + hm(minutes)

    private fun ring(density: Float, fraction: Float, color: Int): Bitmap {
        val size = (72 * density).toInt()
        val stroke = 7 * density
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        val p = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = stroke
            strokeCap = Paint.Cap.ROUND
        }
        val r = RectF(stroke / 2, stroke / 2, size - stroke / 2, size - stroke / 2)
        p.color = TRACK
        c.drawArc(r, 0f, 360f, false, p)
        if (fraction > 0f) {
            p.color = color
            c.drawArc(r, -90f, 360f * fraction, false, p)
        }
        return bmp
    }

    private fun squares(density: Float, states: List<String>): Bitmap {
        val cell = 14 * density
        val gap = 5 * density
        val w = (7 * cell + 6 * gap).toInt()
        val bmp = Bitmap.createBitmap(w, cell.toInt(), Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        val fill = Paint(Paint.ANTI_ALIAS_FLAG)
        val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 1.5f * density
        }
        val radius = 3 * density
        states.forEachIndexed { i, s ->
            val x = i * (cell + gap)
            val r = RectF(x + 1, 1f, x + cell - 1, cell - 1)
            when (s) {
                "productive" -> { fill.color = GREEN; c.drawRoundRect(r, radius, radius, fill) }
                "saved" -> { fill.color = AMBER; c.drawRoundRect(r, radius, radius, fill) }
                "missed" -> { fill.color = RED; c.drawRoundRect(r, radius, radius, fill) }
                "rest" -> { fill.color = BLUE; c.drawRoundRect(r, radius, radius, fill) }
                "pending" -> { line.color = AMBER; c.drawRoundRect(r, radius, radius, line) }
                "today" -> { line.color = Color.WHITE; c.drawRoundRect(r, radius, radius, line) }
                else -> { line.color = TRACK; c.drawRoundRect(r, radius, radius, line) }
            }
        }
        return bmp
    }
}
