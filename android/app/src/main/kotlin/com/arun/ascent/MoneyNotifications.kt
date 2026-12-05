package com.arun.ascent

import android.app.Notification
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.provider.Settings
import android.service.notification.StatusBarNotification
import org.json.JSONObject
import java.io.File

/// Payment alerts from bank and UPI apps, for the money engine.
///
/// Only notifications from [apps] are looked at, only while the user has
/// it turned on, and only ones that mention money are kept: title and text
/// go into a small private queue file that Dart reads and empties the next
/// time Ascent opens. Nothing from any other app is read or stored.
object MoneyNotifications {
    /// Package → name shown in Ascent.
    val apps = linkedMapOf(
        "com.google.android.apps.nbu.paisa.user" to "Google Pay",
        "com.phonepe.app" to "PhonePe",
        "net.one97.paytm" to "Paytm",
        "in.org.npci.upiapp" to "BHIM",
        "com.dreamplug.androidapp" to "CRED",
        "com.mobikwik_new" to "MobiKwik",
        "com.freecharge.android" to "Freecharge",
        "com.amazon.mShop.android.shopping" to "Amazon Pay",
        "com.snapwork.hdfc" to "HDFC Bank",
        "com.hdfcbank.payzapp" to "HDFC PayZapp",
        "com.sbi.lotusintouch" to "SBI YONO",
        "com.sbi.upi" to "SBI Pay",
        "com.csam.icici.bank.imobile" to "ICICI Bank",
        "com.axis.mobile" to "Axis Bank",
        "com.msf.kbank.mobile" to "Kotak Bank",
        "com.idfcfirstbank.optimus" to "IDFC First Bank",
        "com.jupiter.money" to "Jupiter",
        "com.fi.money" to "Fi",
    )

    private const val PREFS = "ascent_money_notifications"
    private const val QUEUE = "money_notifications.jsonl"
    private const val MAX_LINES = 2000
    private val money = Regex("(?i)(₹|rs\\.?\\s?\\d|inr\\s?\\d|paid|received|debited|credited|sent|refund)")

    fun enabled(ctx: Context): Boolean =
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean("on", false)

    fun setEnabled(ctx: Context, on: Boolean) {
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean("on", on).apply()
        if (!on) synchronized(this) { File(ctx.filesDir, QUEUE).delete() }
    }

    /// Whether Android lets Ascent's listener see notifications.
    fun access(ctx: Context): Boolean {
        val me = ComponentName(ctx, MusicNotificationListener::class.java)
        return Settings.Secure.getString(ctx.contentResolver, "enabled_notification_listeners")
            ?.split(":")?.any { ComponentName.unflattenFromString(it) == me } == true
    }

    /// The supported apps installed on this phone.
    fun installed(ctx: Context): List<Map<String, String>> = apps.mapNotNull { (pkg, name) ->
        try {
            ctx.packageManager.getPackageInfo(pkg, 0)
            mapOf("package" to pkg, "name" to name)
        } catch (e: PackageManager.NameNotFoundException) {
            null
        }
    }

    fun capture(ctx: Context, sbn: StatusBarNotification) {
        val name = apps[sbn.packageName] ?: return
        if (!enabled(ctx)) return
        val n = sbn.notification
        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        if (n.flags and Notification.FLAG_ONGOING_EVENT != 0) return
        val e = n.extras
        val title = e.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val text = (e.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: e.getCharSequence(Notification.EXTRA_TEXT))
            ?.toString().orEmpty()
        val body = listOf(title, text).filter { it.isNotBlank() }.joinToString(". ")
        if (!money.containsMatchIn(body)) return
        val line = JSONObject()
            .put("id", "${sbn.packageName}:${sbn.id}:${sbn.postTime}")
            .put("app", name)
            .put("body", body)
            .put("at", sbn.postTime)
            .toString()
        synchronized(this) {
            val f = File(ctx.filesDir, QUEUE)
            f.appendText(line + "\n")
            val lines = f.readLines()
            if (lines.size > MAX_LINES) f.writeText(lines.takeLast(MAX_LINES).joinToString("\n") + "\n")
        }
    }

    /// Everything captured since the last call, oldest first; the queue is
    /// emptied.
    fun drain(ctx: Context): List<Map<String, Any>> {
        val lines = synchronized(this) {
            val f = File(ctx.filesDir, QUEUE)
            if (!f.exists()) return emptyList()
            val l = f.readLines()
            f.delete()
            l
        }
        return lines.mapNotNull { l ->
            try {
                val o = JSONObject(l)
                mapOf("id" to o.getString("id"), "app" to o.getString("app"), "body" to o.getString("body"), "at" to o.getLong("at"))
            } catch (e: Exception) {
                null
            }
        }
    }
}
