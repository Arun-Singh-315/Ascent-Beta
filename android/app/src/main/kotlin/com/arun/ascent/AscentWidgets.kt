package com.arun.ascent

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.os.Build
import android.content.Context
import android.content.Intent
import android.view.View
import android.widget.RemoteViews
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.text.NumberFormat
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Home-screen widgets. The app writes one JSON snapshot (Now, Today, Water)
 * whenever its data changes; the widgets only draw it. Water taps made while
 * the app is closed wait in a small queue and the app logs them with the
 * time they were tapped, so nothing is lost and the database stays the
 * single source of truth.
 */
object AscentWidgets {
    private const val PREFS = "ascent_widgets"
    private const val SNAPSHOT = "snapshot"
    private const val WATER = "water_pending"
    const val ACTION_ADD_WATER = "com.arun.ascent.widget.ADD_WATER"
    const val WATER_STEP_ML = 250

    /** Set while the app runs, so a widget tap can tell it at once. */
    var channel: MethodChannel? = null

    private val kinds = mapOf(
        "now" to NowWidget::class.java,
        "today" to TodayWidget::class.java,
        "water" to WaterWidget::class.java,
        "capture" to CaptureWidget::class.java,
    )

    /** Whether the launcher lets an app offer "Add widget?" itself. */
    fun canPin(c: Context): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            AppWidgetManager.getInstance(c).isRequestPinAppWidgetSupported

    /** Kinds already on the home screen. */
    fun placed(c: Context): List<String> {
        val m = AppWidgetManager.getInstance(c)
        return kinds.filter { (_, cls) -> m.getAppWidgetIds(ComponentName(c, cls)).isNotEmpty() }.keys.toList()
    }

    /** Shows the launcher's own "Add widget?" prompt for [kind]. */
    fun pin(c: Context, kind: String): Boolean {
        val cls = kinds[kind] ?: return false
        if (!canPin(c)) return false
        return AppWidgetManager.getInstance(c).requestPinAppWidget(ComponentName(c, cls), null, null)
    }

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
    private fun today(): String = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())

    fun update(c: Context, json: String) {
        prefs(c).edit().putString(SNAPSHOT, json).apply()
        refresh(c)
    }

    fun refresh(c: Context) {
        val m = AppWidgetManager.getInstance(c)
        for (cls in listOf(NowWidget::class.java, TodayWidget::class.java, WaterWidget::class.java, CaptureWidget::class.java)) {
            val ids = m.getAppWidgetIds(ComponentName(c, cls))
            if (ids.isEmpty()) continue
            for (id in ids) m.updateAppWidget(id, views(c, cls))
        }
    }

    /** Queues one glass and redraws; the app logs it next time it runs. */
    fun addWater(c: Context) {
        val list = JSONArray(prefs(c).getString(WATER, "[]"))
        list.put(JSONObject().put("ml", WATER_STEP_ML).put("at", System.currentTimeMillis()))
        prefs(c).edit().putString(WATER, list.toString()).apply()
        refresh(c)
        try { channel?.invokeMethod("waterAdded", null) } catch (_: Exception) {}
    }

    /** Hands queued taps to the app and clears them. */
    fun drainWater(c: Context): List<Map<String, Any>> {
        val list = JSONArray(prefs(c).getString(WATER, "[]"))
        prefs(c).edit().putString(WATER, "[]").apply()
        return (0 until list.length()).map {
            val o = list.getJSONObject(it)
            mapOf("ml" to o.getInt("ml"), "at" to o.getLong("at"))
        }
    }

    private fun pendingToday(c: Context): Int {
        val list = JSONArray(prefs(c).getString(WATER, "[]"))
        val day = today()
        val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        var ml = 0
        for (i in 0 until list.length()) {
            val o = list.getJSONObject(i)
            if (fmt.format(Date(o.getLong("at"))) == day) ml += o.getInt("ml")
        }
        return ml
    }

    private fun open(c: Context, route: String, code: Int): PendingIntent {
        val i = Intent(c, MainActivity::class.java)
            .putExtra("ascent_route", route)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(c, code, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    private fun color(c: Context, id: Int) = c.getColor(id)

    fun views(c: Context, cls: Class<*>): RemoteViews {
        val raw = prefs(c).getString(SNAPSHOT, null)
        val snap = try { if (raw == null) null else JSONObject(raw) } catch (_: Exception) { null }
        // Yesterday's snapshot is never shown as today.
        val fresh = snap != null && snap.optString("day") == today()
        return when (cls) {
            NowWidget::class.java -> now(c, if (fresh) snap!!.optJSONObject("now") else null)
            TodayWidget::class.java -> today(c, if (fresh) snap!!.optJSONObject("today") else null)
            WaterWidget::class.java -> water(c, snap?.optJSONObject("water"), fresh)
            else -> RemoteViews(c.packageName, R.layout.widget_capture).apply {
                setOnClickPendingIntent(R.id.widget_root, open(c, "/home?mode=capture", 7104))
            }
        }
    }

    private fun now(c: Context, now: JSONObject?): RemoteViews {
        val v = RemoteViews(c.packageName, R.layout.widget_now)
        if (now == null) {
            v.setTextViewText(R.id.now_eyebrow, "Now")
            v.setTextColor(R.id.now_eyebrow, color(c, R.color.widget_action))
            v.setTextViewText(R.id.now_title, "Open Ascent to see today")
            v.setTextViewText(R.id.now_meta, "")
            v.setOnClickPendingIntent(R.id.widget_root, open(c, "/home", 7101))
            return v
        }
        val eyebrow = now.optString("eyebrow", "Now")
        v.setTextViewText(R.id.now_eyebrow, eyebrow)
        v.setTextColor(R.id.now_eyebrow, color(c, when (eyebrow) {
            "Overdue" -> R.color.widget_danger
            "All done" -> R.color.widget_success
            else -> R.color.widget_action
        }))
        v.setTextViewText(R.id.now_title, now.optString("title"))
        val meta = now.optString("meta")
        v.setTextViewText(R.id.now_meta, meta)
        v.setViewVisibility(R.id.now_meta, if (meta.isEmpty()) View.GONE else View.VISIBLE)
        v.setOnClickPendingIntent(R.id.widget_root, open(c, now.optString("route", "/home"), 7101))
        return v
    }

    private val rowIds = listOf(
        Triple(R.id.today_row_0, R.id.today_time_0, R.id.today_title_0),
        Triple(R.id.today_row_1, R.id.today_time_1, R.id.today_title_1),
        Triple(R.id.today_row_2, R.id.today_time_2, R.id.today_title_2),
        Triple(R.id.today_row_3, R.id.today_time_3, R.id.today_title_3),
    )

    private fun today(c: Context, today: JSONObject?): RemoteViews {
        val v = RemoteViews(c.packageName, R.layout.widget_today)
        val rows = today?.optJSONArray("rows") ?: JSONArray()
        v.setTextViewText(R.id.today_summary, today?.optString("summary") ?: "")
        for ((i, ids) in rowIds.withIndex()) {
            if (i >= rows.length()) { v.setViewVisibility(ids.first, View.GONE); continue }
            val r = rows.getJSONObject(i)
            val done = r.optBoolean("done")
            v.setViewVisibility(ids.first, View.VISIBLE)
            v.setTextViewText(ids.second, r.optString("time"))
            v.setTextViewText(ids.third, if (done) "✓ " + r.optString("title") else r.optString("title"))
            v.setTextColor(ids.third, color(c, if (done) R.color.widget_label_tertiary else R.color.widget_label))
        }
        v.setViewVisibility(R.id.today_empty, if (rows.length() == 0) View.VISIBLE else View.GONE)
        v.setTextViewText(R.id.today_empty, if (today == null) "Open Ascent to see today" else "Nothing planned. Tap to add.")
        val more = today?.optInt("more") ?: 0
        v.setViewVisibility(R.id.today_more, if (more > 0) View.VISIBLE else View.GONE)
        v.setTextViewText(R.id.today_more, "Show all ($more more)")
        v.setOnClickPendingIntent(R.id.widget_root, open(c, "/things", 7102))
        return v
    }

    private fun water(c: Context, water: JSONObject?, fresh: Boolean): RemoteViews {
        val v = RemoteViews(c.packageName, R.layout.widget_water)
        val logged = if (fresh) water?.optInt("ml") ?: 0 else 0
        val goal = water?.optInt("goal")?.takeIf { it > 0 } ?: 2000
        val ml = logged + pendingToday(c)
        val nf = NumberFormat.getIntegerInstance()
        v.setTextViewText(R.id.water_amount, if (ml == 0) "–" else "${nf.format(ml)} ml")
        v.setTextViewText(R.id.water_goal, "of ${nf.format(goal)} ml")
        v.setProgressBar(R.id.water_progress, 100, (ml * 100 / goal).coerceIn(0, 100), false)
        v.setOnClickPendingIntent(R.id.widget_root, open(c, "/hydration", 7103))
        val add = Intent(c, WaterWidget::class.java).setAction(ACTION_ADD_WATER)
        v.setOnClickPendingIntent(R.id.water_add, PendingIntent.getBroadcast(c, 7105, add, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
        return v
    }
}

/** Shared drawing for every Ascent widget. */
abstract class AscentWidget : AppWidgetProvider() {
    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) {
        for (id in ids) m.updateAppWidget(id, AscentWidgets.views(c, javaClass))
    }
}

class NowWidget : AscentWidget()
class TodayWidget : AscentWidget()
class CaptureWidget : AscentWidget()
class WaterWidget : AscentWidget() {
    override fun onReceive(c: Context, intent: Intent) {
        if (intent.action == AscentWidgets.ACTION_ADD_WATER) AscentWidgets.addWater(c)
        else super.onReceive(c, intent)
    }
}
