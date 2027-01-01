package com.arun.ascent

import android.content.Intent
import android.os.Bundle
import androidx.health.connect.client.PermissionController
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import android.content.Context
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.TimeZone

class MainActivity : FlutterFragmentActivity() {
    private var liveChannel: MethodChannel? = null
    private var smsPermissionResult: MethodChannel.Result? = null
    private val SMS_PERMISSION_CODE = 4107
    private val CONTACTS_PERMISSION_CODE = 4108
    private val CALL_PERMISSION_CODE = 4109
    private val PICK_CONTACT_CODE = 4110
    private var contactsPermissionResult: MethodChannel.Result? = null
    private var pickResult: MethodChannel.Result? = null
    private var pendingCall: String? = null
    private var callResult: MethodChannel.Result? = null
    private val healthScope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var healthResult: MethodChannel.Result? = null
    private val healthLauncher = registerForActivityResult(
        PermissionController.createRequestPermissionResultContract(),
    ) { granted ->
        healthResult?.success(HealthBridge.names(granted))
        healthResult = null
    }

    /// Health Connect asks the app to explain why it wants access: open
    /// Ascent's Health Connect page.
    private fun routeHealthRationale(i: Intent?) {
        val a = i?.action ?: return
        if (a == "androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE" || a == "android.intent.action.VIEW_PERMISSION_USAGE") {
            i.putExtra("ascent_route", "/health")
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        intent?.let {
            // A window Android rebuilds has handled its share already.
            val again = savedInstanceState != null && SharedFiles.isShare(it)
            setIntent(if (again) SharedFiles.plain(this) else SharedFiles.safe(this, it))
        }
        routeHealthRationale(intent)
        QuickShortcuts.install(this)
        super.onCreate(savedInstanceState)
    }

    /// Calls straight away when allowed; otherwise opens the dialer with the
    /// number filled in.
    private fun placeCall(phone: String): String {
        val uri = Uri.parse("tel:" + Uri.encode(phone))
        return if (PhoneContacts.canCall(this)) {
            try { startActivity(Intent(Intent.ACTION_CALL, uri)); "called" }
            catch (e: Exception) { startActivity(Intent(Intent.ACTION_DIAL, uri)); "dialer" }
        } else { startActivity(Intent(Intent.ACTION_DIAL, uri)); "dialer" }
    }

    @Deprecated("Contact picker result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_CONTACT_CODE) return
        val result = pickResult ?: return
        pickResult = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) { result.success(null); return }
        try {
            contentResolver.query(uri, arrayOf(
                android.provider.ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                android.provider.ContactsContract.CommonDataKinds.Phone.NUMBER,
            ), null, null, null)?.use { cur ->
                if (cur.moveToFirst()) {
                    result.success(mapOf("name" to (cur.getString(0) ?: ""), "phone" to (cur.getString(1) ?: "")))
                    return
                }
            }
            result.success(null)
        } catch (e: Exception) { result.success(null) }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == SMS_PERMISSION_CODE) {
            smsPermissionResult?.success(BankSms.granted(this))
            smsPermissionResult = null
        }
        if (requestCode == CONTACTS_PERMISSION_CODE) {
            contactsPermissionResult?.success(PhoneContacts.granted(this))
            contactsPermissionResult = null
        }
        if (requestCode == CALL_PERMISSION_CODE) {
            val phone = pendingCall
            pendingCall = null
            val r = callResult
            callResult = null
            r?.success(if (phone == null) "none" else placeCall(phone))
        }
    }
    private var reusedEngine = false
    override fun provideFlutterEngine(context: Context): FlutterEngine {
        val cache = FlutterEngineCache.getInstance()
        val existing = cache.get("ascent_main")
        if (existing != null) { reusedEngine = true; return existing }
        val engine = FlutterEngine(context.applicationContext)
        cache.put("ascent_main", engine)
        // FlutterFragmentActivity destroys an engine it was given here when
        // the Activity closes, whatever shouldDestroyEngineWithHost says. A
        // dead engine must never reach a reopened Activity: Android then
        // crashes on the first rotation or resize.
        // Once per engine, not per Activity: a trip is followed while closed.
        val ticks = TripTicks(context.applicationContext, engine.dartExecutor.binaryMessenger)
        engine.addEngineLifecycleListener(object : FlutterEngine.EngineLifecycleListener {
            override fun onPreEngineRestart() {}
            override fun onEngineWillDestroy() {
                ticks.stop()
                if (cache.get("ascent_main") === engine) cache.remove("ascent_main")
            }
        })
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        return engine
    }
    // Live timers retain their single Dart authority when the Activity closes.
    override fun shouldDestroyEngineWithHost(): Boolean = false
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/device-timezone").setMethodCallHandler { call, result ->
            if (call.method == "getTimeZone") result.success(TimeZone.getDefault().id) else result.notImplemented()
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/music").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "status" -> result.success(MusicCompanion.status(this))
                    "settings" -> { startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)); result.success(null) }
                    "control" -> result.success(MusicCompanion.control(this, call.argument<String>("package"), call.argument<String>("action")))
                    "history" -> result.success(MediaHistory.list(this))
                    "forget" -> { MediaHistory.forget(this); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("music_unavailable", "Music access unavailable", null) }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/notification-groups").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "schedule" -> NotificationGroups.schedule(this, call.argument<Int>("id")!!, call.argument<Number>("at")!!.toLong())
                    "cancel" -> NotificationGroups.cancel(this, call.argument<Int>("id")!!)
                    "clear" -> NotificationGroups.clear(this)
                    "refresh" -> NotificationGroups.refresh(this)
                    else -> { result.notImplemented(); return@setMethodCallHandler }
                }
                result.success(null)
            } catch (e: Exception) { result.error("group_unavailable", e.message, null) }
        }
        NotificationGroups.refresh(this)
        // Home-screen widgets: the app sends snapshots and collects water taps.
        val widgets = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/home-widgets")
        AscentWidgets.channel = widgets
        widgets.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "update" -> { AscentWidgets.update(this, call.argument<String>("json")!!); result.success(null) }
                    "drainWater" -> result.success(AscentWidgets.drainWater(this))
                    "canPin" -> result.success(AscentWidgets.canPin(this))
                    "placed" -> result.success(AscentWidgets.placed(this))
                    "pin" -> result.success(AscentWidgets.pin(this, call.argument<String>("kind")!!))
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("widgets_unavailable", e.message, null) }
        }
        // Health Connect: steps and sleep in, water out (HealthBridge.kt).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/health").setMethodCallHandler { call, result ->
            if (call.method == "status") { result.success(HealthBridge.status(this)); return@setMethodCallHandler }
            if (call.method == "request") {
                if (HealthBridge.status(this) != "available") { result.success(emptyList<String>()); return@setMethodCallHandler }
                healthResult?.success(emptyList<String>())
                healthResult = result
                try { healthLauncher.launch(HealthBridge.PERMISSIONS) }
                catch (e: Exception) { healthResult = null; result.success(emptyList<String>()) }
                return@setMethodCallHandler
            }
            if (call.method == "open") { HealthBridge.open(this); result.success(null); return@setMethodCallHandler }
            healthScope.launch {
                try {
                    when (call.method) {
                        "granted" -> result.success(HealthBridge.granted(this@MainActivity))
                        "steps" -> result.success(HealthBridge.stepsByDay(this@MainActivity, call.argument<Number>("from")!!.toLong(), call.argument<Number>("to")!!.toLong()))
                        "sleep" -> result.success(HealthBridge.sleep(this@MainActivity, call.argument<Number>("from")!!.toLong(), call.argument<Number>("to")!!.toLong()))
                        "writeWater" -> { HealthBridge.writeWater(this@MainActivity, call.argument<List<Map<String, Any>>>("logs") ?: emptyList()); result.success(null) }
                        "deleteWater" -> { HealthBridge.deleteWater(this@MainActivity, (call.argument<List<Number>>("ids") ?: emptyList()).map { it.toLong() }); result.success(null) }
                        "revoke" -> { HealthBridge.revoke(this@MainActivity); result.success(null) }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) { result.error("health_unavailable", e.message, null) }
            }
        }
        // A to-do's one-tap action: open a link, an app or a chat (OpenApps.kt).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/open").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "view" -> result.success(OpenApps.view(this, call.argument<String>("uri")!!, call.argument<String>("package")))
                    "launch" -> result.success(OpenApps.launch(this, call.argument<String>("package")!!))
                    "sharesReady" -> { result.success(null); SharedFiles.ready()?.let { onNewIntent(it) } }
                    "chat" -> result.success(OpenApps.chat(this, call.argument<String>("phone")!!))
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.success(false) }
        }
        // Share text straight into WhatsApp (or WhatsApp Business); false
        // when neither is installed, so Dart falls back to the share sheet.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/whatsapp").setMethodCallHandler { call, result ->
            if (call.method != "send") { result.notImplemented(); return@setMethodCallHandler }
            val text = call.argument<String>("text") ?: ""
            var sent = false
            for (pkg in listOf("com.whatsapp", "com.whatsapp.w4b")) {
                try {
                    startActivity(Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        setPackage(pkg)
                        putExtra(Intent.EXTRA_TEXT, text)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    })
                    sent = true
                    break
                } catch (e: Exception) { }
            }
            result.success(sent)
        }
        // Travel: a ticket PDF as pictures for the on-phone text reader.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/pdf").setMethodCallHandler { call, result ->
            if (call.method == "write") {
                val name = call.argument<String>("name")
                val blocks = call.argument<List<Map<String, Any?>>>("blocks")
                if (name == null || blocks == null) {
                    result.error("bad_args", "Missing PDF name or blocks", null)
                    return@setMethodCallHandler
                }
                Thread {
                    val path = try { PdfWriter.write(this, name, blocks) } catch (e: Throwable) { null }
                    runOnUiThread { result.success(path) }
                }.start()
                return@setMethodCallHandler
            }
            if (call.method == "copyUri") {
                val uriStr = call.argument<String>("uri")
                if (uriStr.isNullOrBlank()) {
                    result.error("bad_args", "Missing URI", null)
                    return@setMethodCallHandler
                }
                Thread {
                    val done: () -> Unit = try {
                        val uri = android.net.Uri.parse(uriStr)
                        val ext = if (contentResolver.getType(uri)?.contains("pdf", ignoreCase = true) == true) ".pdf" else ""
                        val tmp = java.io.File(cacheDir, "picked-${java.util.UUID.randomUUID()}$ext")
                        contentResolver.openInputStream(uri)?.use { input ->
                            tmp.outputStream().use { out -> input.copyTo(out) }
                        } ?: throw java.io.IOException("Could not open URI stream");
                        { result.success(tmp.path) }
                    } catch (e: Throwable) {
                        val detail = "${e.javaClass.simpleName}: ${e.message ?: "unknown"}"
                        { result.error("unreadable", detail, null) }
                    }
                    runOnUiThread { done() }
                }.start()
                return@setMethodCallHandler
            }
            if (call.method == "text") {
                val path = call.argument<String>("path")
                if (path.isNullOrBlank()) {
                    result.error("bad_args", "Missing PDF path", null)
                    return@setMethodCallHandler
                }
                val password = call.argument<String>("password")
                Thread {
                    val done: () -> Unit = try {
                        val extracted = PdfPages.extractText(this, path, password);
                        { result.success(extracted) }
                    } catch (e: PdfPages.Locked) {
                        { result.error("locked", "This PDF has a password", e.canAsk) }
                    } catch (e: Throwable) {
                        { result.success("") }
                    }
                    runOnUiThread { done() }
                }.start()
                return@setMethodCallHandler
            }
            if (call.method != "pages") { result.notImplemented(); return@setMethodCallHandler }
            val path = call.argument<String>("path")
            if (path.isNullOrBlank()) {
                result.error("bad_args", "Missing PDF path", null)
                return@setMethodCallHandler
            }
            val password = call.argument<String>("password")
            Thread {
                val done: () -> Unit = try {
                    val pages = PdfPages.render(this, path, password);
                    { result.success(pages) }
                } catch (e: PdfPages.Locked) {
                    { result.error("locked", "This PDF has a password", e.canAsk) }
                } catch (e: Throwable) {
                    val detail = "${e.javaClass.simpleName}: ${e.message ?: "unknown"}"
                    { result.error("unreadable", detail, null) }
                }
                runOnUiThread { done() }
            }.start()
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/secure").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "seal" -> result.success(SecureBox.seal(call.argument<String>("text")!!))
                    "open" -> result.success(SecureBox.open(call.argument<String>("text")!!))
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("secure_unavailable", "Secure storage unavailable", null) }
        }
        // Money: payment-app alerts captured by the notification listener.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/money-notifications").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "access" -> result.success(MoneyNotifications.access(this))
                    "settings" -> { startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)); result.success(null) }
                    "setEnabled" -> { MoneyNotifications.setEnabled(this, call.argument<Boolean>("on") == true); result.success(null) }
                    "installed" -> result.success(MoneyNotifications.installed(this))
                    "drain" -> result.success(MoneyNotifications.drain(this))
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("notifications_unavailable", e.message, null) }
        }
        // "Call mom": contacts and one-tap calls.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/contacts").setMethodCallHandler { call, result ->
            when (call.method) {
                "granted" -> result.success(PhoneContacts.granted(this))
                "request" -> {
                    if (PhoneContacts.granted(this)) { result.success(true); return@setMethodCallHandler }
                    contactsPermissionResult?.success(false)
                    contactsPermissionResult = result
                    requestPermissions(arrayOf(android.Manifest.permission.READ_CONTACTS), CONTACTS_PERMISSION_CODE)
                }
                "search" -> {
                    val words = call.argument<List<String>>("words") ?: emptyList()
                    val limit = call.argument<Int>("limit") ?: 8
                    Thread {
                        try {
                            val rows = PhoneContacts.search(this, words, limit)
                            runOnUiThread { result.success(rows) }
                        } catch (e: Exception) { runOnUiThread { result.success(emptyList<Map<String, String>>()) } }
                    }.start()
                }
                "pick" -> {
                    pickResult?.success(null)
                    pickResult = result
                    try {
                        @Suppress("DEPRECATION")
                        startActivityForResult(Intent(Intent.ACTION_PICK, android.provider.ContactsContract.CommonDataKinds.Phone.CONTENT_URI), PICK_CONTACT_CODE)
                    } catch (e: Exception) { pickResult = null; result.success(null) }
                }
                "call" -> {
                    val phone = call.argument<String>("phone")
                    if (phone.isNullOrBlank()) { result.success("none"); return@setMethodCallHandler }
                    if (PhoneContacts.canCall(this) || getSharedPreferences("ascent_calls", MODE_PRIVATE).getBoolean("asked", false)) {
                        result.success(placeCall(phone)); return@setMethodCallHandler
                    }
                    // First call ever: ask once to call directly; the dialer is the fallback.
                    getSharedPreferences("ascent_calls", MODE_PRIVATE).edit().putBoolean("asked", true).apply()
                    callResult?.success("none")
                    callResult = result
                    pendingCall = phone
                    requestPermissions(arrayOf(android.Manifest.permission.CALL_PHONE), CALL_PERMISSION_CODE)
                }
                else -> result.notImplemented()
            }
        }
        // Bank SMS for Money and booking SMS for Travel: each read only on the
        // user's say-so, filtered here.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/sms").setMethodCallHandler { call, result ->
            when (call.method) {
                "granted" -> result.success(BankSms.granted(this))
                "request" -> {
                    if (BankSms.granted(this)) { result.success(true); return@setMethodCallHandler }
                    smsPermissionResult?.success(false)
                    smsPermissionResult = result
                    requestPermissions(arrayOf(android.Manifest.permission.READ_SMS), SMS_PERMISSION_CODE)
                }
                "inbox" -> {
                    val since = call.argument<Number>("since")?.toLong() ?: 0L
                    val limit = call.argument<Int>("limit") ?: 5000
                    Thread {
                        try {
                            val rows = BankSms.inbox(this, since, limit)
                            runOnUiThread { result.success(rows) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("sms_unavailable", e.message, null) }
                        }
                    }.start()
                }
                "tickets" -> {
                    val since = call.argument<Number>("since")?.toLong() ?: 0L
                    val limit = call.argument<Int>("limit") ?: 60
                    Thread {
                        try {
                            val rows = TravelSms.inbox(this, since, limit)
                            runOnUiThread { result.success(rows) }
                        } catch (e: Exception) {
                            runOnUiThread { result.error("sms_unavailable", e.message, null) }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
        val speech = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/speech")
        Speech.bridge = speech
        speech.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "speak" -> Speech.speak(this, call.argument<String>("text")!!, call.argument<String>("id")!!, result)
                    "stop" -> { Speech.stop(); result.success(null) }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("speech_unavailable", e.message, null) }
        }
        liveChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/live-sessions")
        LiveSessions.bridge = liveChannel
        liveChannel!!.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "update" -> { LiveSessions.update(this, JSONObject(call.arguments as Map<*,*>)); result.success(true) }
                    "cancel" -> { LiveSessions.cancel(this, call.argument<String>("route")!!); result.success(true) }
                    "consumeIntent" -> { result.success(mapOf("route" to intent.getStringExtra("ascent_route"), "action" to intent.getStringExtra("ascent_action"))); intent.removeExtra("ascent_route"); intent.removeExtra("ascent_action") }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("session_unavailable", e.message, null) }
        }
        val alarms = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ascent/reminder-alarms")
        AlarmStore.bridge = alarms
        alarms.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "schedule" -> result.success(AlarmStore.schedule(this, call.argument<Int>("id")!!, call.argument<String>("title")!!, call.argument<Number>("at")!!.toLong()))
                    "cancel" -> { AlarmStore.cancel(this, call.argument<Int>("id")!!); result.success(null) }
                    "cancelAll" -> { for (row in AlarmStore.all(this)) AlarmStore.cancel(this, row.getInt("id")); AlarmStore.prefs(this).edit().putString("events", "[]").commit(); result.success(null) }
                    "act" -> result.success(AlarmStore.act(this, call.argument<Int>("id")!!, call.argument<String>("action")!!))
                    "events" -> { val events = AlarmStore.events(this); result.success((0 until events.length()).map { i -> val row = events.getJSONObject(i); row.keys().asSequence().associateWith { key -> row.get(key) } }) }
                    "ack" -> { AlarmStore.ack(this, call.argument<List<String>>("tokens")!!); result.success(null) }
                    "ringing" -> result.success(AlarmStore.ringing(this).mapNotNull { id -> AlarmStore.alarm(this, id)?.let { mapOf("id" to id, "title" to it.getString("title")) } })
                    "status" -> result.success(mapOf("serviceRunning" to AlarmRingingService.running, "soundPlaying" to AlarmRingingService.soundPlaying()))
                    "access" -> result.success(mapOf("exact" to AlarmStore.canExact(this), "fullScreen" to AlarmStore.canFull(this), "notifications" to AlarmStore.allowed(this)))
                    "requestAccess" -> {
                        if (Build.VERSION.SDK_INT >= 34 && !AlarmStore.canFull(this)) startActivity(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.parse("package:$packageName")))
                        else if (Build.VERSION.SDK_INT >= 31 && !AlarmStore.canExact(this)) startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:$packageName")))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) { result.error("alarm_unavailable", e.message, null) }
        }
        if (reusedEngine && intent.getStringExtra("ascent_route") != null) {
            liveChannel?.invokeMethod("open", mapOf("route" to intent.getStringExtra("ascent_route"), "action" to intent.getStringExtra("ascent_action")))
            intent.removeExtra("ascent_route"); intent.removeExtra("ascent_action")
        }
    }
    override fun onNewIntent(raw: Intent) {
        val intent = SharedFiles.safe(this, raw)
        if (SharedFiles.hold(intent)) { super.onNewIntent(SharedFiles.plain(this)); return }
        super.onNewIntent(intent)
        setIntent(intent)
        routeHealthRationale(intent)
        val route = intent.getStringExtra("ascent_route")
        if (route != null) {
            liveChannel?.invokeMethod("open", mapOf("route" to route, "action" to intent.getStringExtra("ascent_action")))
            intent.removeExtra("ascent_route"); intent.removeExtra("ascent_action")
        }
    }
}
