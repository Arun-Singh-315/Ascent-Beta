package com.arun.ascent

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.provider.Telephony

/// Reads bank and payment messages from the SMS inbox for the money
/// engine. Only messages from short alphanumeric senders ("VM-HDFCBK")
/// that mention money are returned; personal messages (from phone
/// numbers) and everything else are skipped here and never reach Dart.
object BankSms {
    fun granted(ctx: Context): Boolean =
        ctx.checkSelfPermission(Manifest.permission.READ_SMS) == PackageManager.PERMISSION_GRANTED

    private val money = Regex(
        "(?i)(rs\\.?|inr|₹|usd|debited|credited|spent|withdrawn|refund|reversed|a/c|acct|upi)"
    )

    fun looksFinancial(address: String?, body: String?): Boolean {
        if (address.isNullOrBlank() || body.isNullOrBlank()) return false
        // Banks send from headers with letters; a phone number is a person.
        if (!address.any { it.isLetter() }) return false
        return money.containsMatchIn(body)
    }

    /// Inbox messages received after [since] (epoch ms), oldest first,
    /// at most [limit].
    fun inbox(ctx: Context, since: Long, limit: Int): List<Map<String, Any>> {
        if (!granted(ctx)) return emptyList()
        val out = ArrayList<Map<String, Any>>()
        ctx.contentResolver.query(
            Telephony.Sms.Inbox.CONTENT_URI,
            arrayOf(Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE),
            "${Telephony.Sms.DATE} > ?",
            arrayOf(since.toString()),
            "${Telephony.Sms.DATE} ASC",
        )?.use { c ->
            val id = c.getColumnIndexOrThrow(Telephony.Sms._ID)
            val addr = c.getColumnIndexOrThrow(Telephony.Sms.ADDRESS)
            val body = c.getColumnIndexOrThrow(Telephony.Sms.BODY)
            val date = c.getColumnIndexOrThrow(Telephony.Sms.DATE)
            while (c.moveToNext() && out.size < limit) {
                val a = c.getString(addr)
                val b = c.getString(body)
                if (!looksFinancial(a, b)) continue
                out.add(mapOf("id" to c.getLong(id).toString(), "address" to a, "body" to b, "date" to c.getLong(date)))
            }
        }
        return out
    }
}
