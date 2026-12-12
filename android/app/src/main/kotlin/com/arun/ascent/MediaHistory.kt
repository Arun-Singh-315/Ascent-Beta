package com.arun.ascent

import android.app.Notification
import android.content.Context
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject

/// What was last played (a song, a video), so Ascent can offer "Continue".
///
/// Only media playback notifications are looked at (ones carrying a media
/// session, like YouTube's or Spotify's player), and only their title,
/// artist and app. They are kept on this phone, at most 20, newest first,
/// and can be forgotten from Ascent at any time.
object MediaHistory {
    private const val PREFS = "ascent_media"
    private const val KEY = "history"
    private const val MAX = 20

    fun record(context: Context, sbn: StatusBarNotification) {
        if (sbn.packageName == context.packageName) return
        val extras = sbn.notification?.extras ?: return
        if (!extras.containsKey(Notification.EXTRA_MEDIA_SESSION)) return
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim()
        if (title.isNullOrEmpty()) return
        val artist = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim()
        val label = try {
            context.packageManager.getApplicationLabel(
                context.packageManager.getApplicationInfo(sbn.packageName, 0)
            ).toString()
        } catch (_: Exception) { sbn.packageName }
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val old = try { JSONArray(prefs.getString(KEY, "[]")) } catch (_: Exception) { JSONArray() }
        val out = JSONArray()
        out.put(JSONObject().apply {
            put("title", title)
            put("artist", artist ?: "")
            put("package", sbn.packageName)
            put("source", label)
            put("at", System.currentTimeMillis())
        })
        for (i in 0 until old.length()) {
            if (out.length() >= MAX) break
            val o = old.optJSONObject(i) ?: continue
            if (o.optString("package") == sbn.packageName && o.optString("title") == title) continue
            out.put(o)
        }
        prefs.edit().putString(KEY, out.toString()).apply()
    }

    fun list(context: Context): List<Map<String, Any?>> {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val arr = try { JSONArray(prefs.getString(KEY, "[]")) } catch (_: Exception) { JSONArray() }
        return (0 until arr.length()).mapNotNull { i ->
            arr.optJSONObject(i)?.let {
                mapOf(
                    "title" to it.optString("title"),
                    "artist" to it.optString("artist"),
                    "package" to it.optString("package"),
                    "source" to it.optString("source"),
                    "at" to it.optLong("at"),
                )
            }
        }
    }

    fun forget(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().remove(KEY).apply()
    }
}
