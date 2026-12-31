package com.arun.ascent

import android.content.Context
import android.provider.Telephony

/// Finds booking messages (train, flight, bus, hotel) in the SMS inbox for
/// Travel. Only messages from lettered senders ("VM-IRCTCi") that carry a
/// booking number and travel words are returned; personal messages, codes to
/// sign in and everything else are skipped here and never reach Dart.
object TravelSms {
    private val number = Regex(
        "(?i)\\bpnr\\b|\\b(booking|reservation|confirmation|ticket)\\s*(id|no|ref|reference|number|code)\\b"
    )
    private val travel = Regex(
        "(?i)\\b(trn|train|doj|flight|flt|bus|metro|dmrc|bmrcl|cmrl|kmrl|nmrc|jmrc|uber|ola|rapido|blusmart|namma yatri|cab|fastag|boarding|departs?|departure|coach|berth|seats?|check[ -]?in|hotel|irctc|indigo|airlines?)\\b"
    )
    // A sign-in code or a cancelled ticket. "Free cancellation" is neither.
    private val never = Regex("(?i)\\botp (is|for)\\b|\\bis (your|the) (otp|one)|\\bcancell?ed\\b|\\brefund (of|amount|initiated)\\b")

    fun looksBooked(address: String?, body: String?): Boolean {
        if (address.isNullOrBlank() || body.isNullOrBlank()) return false
        if (!address.any { it.isLetter() }) return false
        return number.containsMatchIn(body) && travel.containsMatchIn(body) && !never.containsMatchIn(body)
    }

    /// Booking messages received after [since] (epoch ms), newest first, at
    /// most [limit].
    fun inbox(ctx: Context, since: Long, limit: Int): List<Map<String, Any>> {
        if (!BankSms.granted(ctx)) return emptyList()
        val out = ArrayList<Map<String, Any>>()
        ctx.contentResolver.query(
            Telephony.Sms.Inbox.CONTENT_URI,
            arrayOf(Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY),
            "${Telephony.Sms.DATE} > ?",
            arrayOf(since.toString()),
            "${Telephony.Sms.DATE} DESC",
        )?.use { c ->
            while (c.moveToNext() && out.size < limit) {
                val body = c.getString(2)
                if (looksBooked(c.getString(1), body)) {
                    out.add(mapOf("id" to c.getLong(0).toString(), "body" to body))
                }
            }
        }
        return out
    }
}
