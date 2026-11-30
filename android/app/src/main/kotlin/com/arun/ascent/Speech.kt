package com.arun.ascent

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/// The phone's own text-to-speech, for the voice briefing. Works offline
/// with the installed voice; Dart hears "done" when each line finishes.
object Speech {
    private var tts: TextToSpeech? = null
    private var ready = false
    private val pending = mutableListOf<() -> Unit>()
    var bridge: MethodChannel? = null
    private val main = Handler(Looper.getMainLooper())

    private fun ensure(context: Context, then: () -> Unit) {
        if (ready) { then(); return }
        pending.add(then)
        if (tts != null) return
        tts = TextToSpeech(context.applicationContext) { status ->
            ready = status == TextToSpeech.SUCCESS
            if (ready) {
                val t = tts!!
                val indian = Locale("en", "IN")
                if (t.isLanguageAvailable(indian) >= TextToSpeech.LANG_AVAILABLE) {
                    t.language = indian
                } else {
                    t.language = Locale.getDefault()
                }
                t.setSpeechRate(0.98f)
                t.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(id: String) {}
                    override fun onDone(id: String) {
                        main.post { bridge?.invokeMethod("done", id) }
                    }
                    @Deprecated("Deprecated in Java")
                    override fun onError(id: String) {
                        main.post { bridge?.invokeMethod("done", id) }
                    }
                })
            }
            val run = pending.toList()
            pending.clear()
            run.forEach { it() }
        }
    }

    fun speak(context: Context, text: String, id: String, result: MethodChannel.Result) {
        ensure(context) {
            if (!ready) { result.success(false); return@ensure }
            tts!!.speak(text, TextToSpeech.QUEUE_FLUSH, null, id)
            result.success(true)
        }
    }

    fun stop() { tts?.stop() }

    fun shutdown() {
        tts?.stop()
        tts?.shutdown()
        tts = null
        ready = false
    }
}
