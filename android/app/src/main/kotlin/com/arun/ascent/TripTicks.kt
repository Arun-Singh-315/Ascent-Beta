package com.arun.ascent

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.PowerManager
import android.os.SystemClock
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/// While a trip is followed, wakes Ascent every few minutes for one look at
/// where the phone is. GPS and the processor sleep in between: an Android
/// location request with a long interval was seen to answer with an old spot,
/// or not at all.
class TripTicks(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "ascent/trip-ticks")
    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val power = context.getSystemService(PowerManager::class.java)
    private val action = "${context.packageName}.TRIP_TICK"
    private var every = 0L
    private var listening = false

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(c: Context, i: Intent) {
            if (every == 0L) return
            next()
            // Awake only for the look: let go when it is done, or after 40 s.
            val lock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ascent:trip-tick")
            lock.acquire(40_000)
            val done = { if (lock.isHeld) lock.release() }
            channel.invokeMethod("tick", null, object : MethodChannel.Result {
                override fun success(r: Any?) = done()
                override fun error(code: String, m: String?, d: Any?) = done()
                override fun notImplemented() = done()
            })
        }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> { start((call.arguments as Number).toLong()); result.success(null) }
                "stop" -> { stop(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun intent() = PendingIntent.getBroadcast(
        context, 7301, Intent(action).setPackage(context.packageName),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun start(minutes: Long) {
        every = minutes * 60_000
        if (!listening) {
            ContextCompat.registerReceiver(
                context, receiver, IntentFilter(action), ContextCompat.RECEIVER_NOT_EXPORTED,
            )
            listening = true
        }
        next()
    }

    private fun next() {
        val at = SystemClock.elapsedRealtime() + every
        try {
            alarms.setExactAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, intent())
        } catch (e: SecurityException) {
            // Exact alarms are switched off for Ascent: near enough will do.
            alarms.setAndAllowWhileIdle(AlarmManager.ELAPSED_REALTIME_WAKEUP, at, intent())
        }
    }

    fun stop() {
        every = 0
        alarms.cancel(intent())
        if (listening) context.unregisterReceiver(receiver)
        listening = false
    }
}
