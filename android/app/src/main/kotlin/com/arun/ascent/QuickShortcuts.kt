package com.arun.ascent

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.os.Build

/**
 * Dynamic Android launcher shortcuts (long-press the Ascent icon) for instant
 * 1-tap entry into Check-in, Quick Capture, Planning, and MindSpace.
 *
 * Built dynamically in Kotlin so it automatically targets the installed
 * package (works safely on both production and QA variants).
 */
object QuickShortcuts {
    fun install(ctx: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1) return
        val mgr = ctx.getSystemService(ShortcutManager::class.java) ?: return
        val icon = Icon.createWithResource(ctx, R.drawable.ic_notification_ascent)

        fun shortcut(id: String, shortLabel: String, longLabel: String, route: String): ShortcutInfo {
            val intent = Intent(ctx, MainActivity::class.java)
                .setAction(Intent.ACTION_VIEW)
                .putExtra("ascent_route", route)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            return ShortcutInfo.Builder(ctx, id)
                .setShortLabel(shortLabel)
                .setLongLabel(longLabel)
                .setIcon(icon)
                .setIntent(intent)
                .build()
        }

        try {
            mgr.dynamicShortcuts = listOf(
                shortcut("checkin", "Check-in", "Quick morning check-in", "/morning-checkin"),
                shortcut("capture", "Quick log", "Log spend, task or note", "/home?mode=capture"),
                shortcut("plan", "Plan item", "Add a task or timer", "/add-activity"),
                shortcut("mind", "Thought", "Capture a thought", "/thought-wall"),
            )
        } catch (_: Exception) {
            // Best-effort launcher enhancement; never block app startup.
        }
    }
}
