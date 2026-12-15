package com.arun.ascent

import android.app.*
import android.content.*
import android.net.Uri
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/** Summaries only: the notification plugin remains the authority for dose delivery. */
object NotificationGroups {
    private const val channel = "ascent_group_summaries"
    private val groups = linkedMapOf(
        // Same keys as NotifyGroup in notification_channels.dart.
        "ascent.group.care" to Triple(-1900000001, "Care", "/medicine"),
        "ascent.group.plan" to Triple(-1900000002, "Plan", "/things"),
        "ascent.group.money" to Triple(-1900000003, "Money", "/reminders"),
        "ascent.group.brief" to Triple(-1900000004, "Ascent", "/home")
    )
    private fun prefs(c: Context) = c.getSharedPreferences("ascent_notification_groups", Context.MODE_PRIVATE)
    // Older builds armed one alarm per notification (legacy, cancelled on
    // restore). Now one shared alarm wakes at the soonest due time.
    private const val sharedId = -1900000100
    private fun alarmIntent(c: Context, id: Int) = Intent(c, NotificationGroupReceiver::class.java)
        .setAction("ascent.group.refresh").setData(Uri.parse("ascent://notification-group/$id"))
    private fun pending(c: Context, id: Int) = PendingIntent.getBroadcast(c, id, alarmIntent(c, id), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    private fun store(c: Context, id: Int, at: Long, attempt: Int) {
        val whenAt = maxOf(at, System.currentTimeMillis() + 1200)
        prefs(c).edit().putString(id.toString(), JSONObject().put("at", whenAt).put("attempt", attempt).toString()).apply()
    }
    private fun entries(c: Context): List<Triple<Int, Long, Int>> = prefs(c).all.mapNotNull { (key, value) ->
        val id = key.toIntOrNull() ?: return@mapNotNull null
        val row = runCatching { JSONObject(value as String) }.getOrNull() ?: return@mapNotNull null
        Triple(id, row.optLong("at"), row.optInt("attempt"))
    }

    /** Arms the one shared alarm for the soonest pending refresh, or none. */
    private fun arm(c: Context) {
        val manager = c.getSystemService(AlarmManager::class.java)
        val pi = pending(c, sharedId)
        val next = entries(c).minOfOrNull { it.second }
        if (next == null) { manager.cancel(pi); return }
        val whenAt = maxOf(next, System.currentTimeMillis() + 1200)
        // Summary refreshes are a nicety: never crash for one (Android caps an
        // app at 500 alarms, and reminders need that room more).
        try {
            if (Build.VERSION.SDK_INT < 31 || manager.canScheduleExactAlarms()) manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenAt, pi)
            else manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenAt, pi)
        } catch (_: SecurityException) {
            runCatching { manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenAt, pi) }
        } catch (_: Exception) {}
    }

    fun schedule(c: Context, id: Int, at: Long, attempt: Int = 0) {
        store(c, id, at, attempt)
        arm(c)
    }
    fun cancel(c: Context, id: Int) {
        c.getSystemService(AlarmManager::class.java).cancel(pending(c, id))
        prefs(c).edit().remove(id.toString()).apply()
        arm(c)
        refresh(c)
    }
    fun clear(c: Context) {
        val alarms = c.getSystemService(AlarmManager::class.java)
        for (key in prefs(c).all.keys) key.toIntOrNull()?.let { alarms.cancel(pending(c, it)) }
        alarms.cancel(pending(c, sharedId))
        prefs(c).edit().clear().apply()
        val manager = c.getSystemService(NotificationManager::class.java)
        groups.values.forEach { manager.cancel(it.first) }
    }
    fun restore(c: Context) {
        val now = System.currentTimeMillis()
        val alarms = c.getSystemService(AlarmManager::class.java)
        for ((id, at, _) in entries(c)) {
            // Free the per-notification alarms older builds left behind.
            alarms.cancel(pending(c, id))
            if (at <= now - 86400000L) prefs(c).edit().remove(id.toString()).apply()
        }
        // Old alarms whose entry is already gone share their id with a
        // scheduled notification; free those too.
        val scheduled = c.getSharedPreferences("scheduled_notifications", Context.MODE_PRIVATE)
            .getString("scheduled_notifications", null)
        runCatching {
            val list = JSONArray(scheduled ?: "[]")
            for (i in 0 until list.length()) {
                list.optJSONObject(i)?.optInt("id")?.let { alarms.cancel(pending(c, it)) }
            }
        }
        arm(c)
        runCatching { refresh(c) }
    }
    /** The shared alarm fired: redraw summaries, retry late children, re-arm. */
    fun fired(c: Context) {
        val now = System.currentTimeMillis()
        val active = c.getSystemService(NotificationManager::class.java).activeNotifications.map { it.id }.toSet()
        for ((id, at, attempt) in entries(c)) {
            if (at > now + 1000) continue
            prefs(c).edit().remove(id.toString()).apply()
            // The child may be inexact or delivered after this receiver.
            if (id !in active && attempt < 10) store(c, id, now + if (attempt < 2) 5000L else 60000L, attempt + 1)
        }
        runCatching { refresh(c) }
        arm(c)
    }
    fun refresh(c: Context, removedId: Int? = null) {
        val manager = c.getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(NotificationChannel(channel, "Stacks", NotificationManager.IMPORTANCE_LOW).apply { setSound(null, null); enableVibration(false) })
        val children = manager.activeNotifications.filter { it.id != removedId && it.notification.flags and Notification.FLAG_GROUP_SUMMARY == 0 }
        // "Still not taken" takes the place of the card it follows up (see
        // DoseAlarmSync.nudgeId): never two cards for the same doses.
        val replaced = children.filter { it.id in 2000000000 until 2140000000 }.map { 1500000000 + (it.id - 2000000000) / 2 }.toSet()
        for (row in children) if (row.id in replaced) manager.cancel(row.tag, row.id)
        for ((key, meta) in groups) {
            val rows = children.filter { it.notification.group == key && it.id !in replaced }
            if (rows.isEmpty()) { manager.cancel(meta.first); continue }
            for (row in rows) {
                val deletion = Intent(c, NotificationGroupReceiver::class.java).setAction("ascent.group.dismiss").setData(Uri.parse("ascent://notification-dismiss/${row.id}")).putExtra("id", row.id)
                val pi = PendingIntent.getBroadcast(c, row.id, deletion, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                val child = Notification.Builder.recoverBuilder(c, row.notification).setGroup(key).setGroupAlertBehavior(Notification.GROUP_ALERT_CHILDREN).setOnlyAlertOnce(true).setDeleteIntent(pi).build()
                manager.notify(row.tag, row.id, child)
            }
            val open = Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP).putExtra("ascent_route", meta.third)
            val content = PendingIntent.getActivity(c, meta.first, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            val inbox = Notification.InboxStyle().setBigContentTitle("${meta.second} · ${rows.size} due")
            rows.sortedByDescending { it.postTime }.take(5).forEach { row ->
                inbox.addLine("${row.notification.extras.getCharSequence(Notification.EXTRA_TITLE) ?: "Reminder"} · ${row.notification.extras.getCharSequence(Notification.EXTRA_TEXT) ?: ""}")
            }
            if (rows.size > 5) inbox.addLine("+${rows.size - 5} more")
            val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, channel) else Notification.Builder(c)
            manager.notify(meta.first, builder.setSmallIcon(com.arun.ascent.R.drawable.ic_notification_ascent)
                .setContentTitle("${meta.second} · ${rows.size} due").setContentText(rows.map { it.notification.extras.getCharSequence(Notification.EXTRA_TITLE) ?: "Reminder" }.joinToString(" · "))
                .setContentIntent(content).setStyle(inbox).setGroup(key).setGroupSummary(true)
                .setGroupAlertBehavior(Notification.GROUP_ALERT_CHILDREN).setOnlyAlertOnce(true).setShowWhen(false).build())
        }
    }
}

class NotificationGroupReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> NotificationGroups.restore(context)
            "ascent.group.dismiss" -> NotificationGroups.refresh(context, intent.getIntExtra("id", 0))
            else -> NotificationGroups.fired(context)
        }
    }
}
