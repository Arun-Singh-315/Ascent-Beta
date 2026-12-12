package com.arun.ascent

import android.content.Context
import android.content.Intent
import android.net.Uri

/// A to-do's one-tap action ("Watch Dune", "Order on Swiggy", "Text mom"):
/// opens a link or an app. Each returns false when nothing can open it, so
/// Dart can fall back (a web page, the share sheet) instead of failing.
object OpenApps {
    private fun start(c: Context, i: Intent): Boolean = try {
        c.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true
    } catch (e: Exception) { false }

    /// Opens [uri], in [pkg] when that app is installed.
    fun view(c: Context, uri: String, pkg: String?): Boolean {
        val parsed = Uri.parse(uri)
        if (pkg != null && start(c, Intent(Intent.ACTION_VIEW, parsed).setPackage(pkg))) return true
        return start(c, Intent(Intent.ACTION_VIEW, parsed))
    }

    /// Opens an installed app at its start screen.
    fun launch(c: Context, pkg: String): Boolean {
        val i = c.packageManager.getLaunchIntentForPackage(pkg) ?: return false
        return start(c, i)
    }

    /// A chat with [phone]: WhatsApp (or Business) first, then SMS.
    fun chat(c: Context, phone: String): Boolean {
        var digits = phone.filter { it.isDigit() }
        if (digits.length == 10) digits = "91$digits"
        val wa = Uri.parse("https://wa.me/$digits")
        for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
            if (start(c, Intent(Intent.ACTION_VIEW, wa).setPackage(pkg))) return true
        }
        return start(c, Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:" + Uri.encode(phone))))
    }
}
