package com.arun.ascent

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.provider.ContactsContract

/// Contacts for "Call mom": read only when the user turns it on, and only
/// names and numbers.
object PhoneContacts {
    fun granted(c: Context) =
        c.checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED

    fun canCall(c: Context) =
        c.checkSelfPermission(Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED

    /// People whose name contains any of [words], best first, one row per number.
    fun search(c: Context, words: List<String>, limit: Int): List<Map<String, String>> {
        if (!granted(c) || words.isEmpty()) return emptyList()
        val name = ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME
        val number = ContactsContract.CommonDataKinds.Phone.NUMBER
        val starred = ContactsContract.CommonDataKinds.Phone.STARRED
        val times = ContactsContract.CommonDataKinds.Phone.TIMES_CONTACTED
        val where = words.joinToString(" OR ") { "$name LIKE ?" }
        val args = words.map { "%$it%" }.toTypedArray()
        val out = mutableListOf<Map<String, String>>()
        val seen = mutableSetOf<String>()
        c.contentResolver.query(
            ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
            arrayOf(name, number, starred, times),
            where, args, "$starred DESC, $times DESC, $name ASC",
        )?.use { cur ->
            while (cur.moveToNext() && out.size < limit) {
                val n = cur.getString(0) ?: continue
                val p = cur.getString(1) ?: continue
                val key = p.filter { it.isDigit() }.takeLast(10)
                if (key.isEmpty() || !seen.add(key)) continue
                out.add(mapOf("name" to n, "phone" to p))
            }
        }
        return out
    }
}
