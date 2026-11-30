package com.arun.ascent

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale

/// The phone's own text-to-speech, for the voice briefing. Works offline
/// with the installed voice. Each line is rendered to a small audio file
/// and played by Ascent itself, so newer Android versions (which mute
/// audio from background services) never silence it. Dart hears "done"
/// when a line has finished playing.
object Speech {
    private var tts: TextToSpeech? = null
    private var ready = false
    private val pending = mutableListOf<() -> Unit>()
    private var player: MediaPlayer? = null
    private var appContext: Context? = null
    var bridge: MethodChannel? = null
    private val main = Handler(Looper.getMainLooper())

    private fun file(id: String) = File(appContext!!.cacheDir, "speech_$id.wav")

    private fun done(id: String) {
        main.post { bridge?.invokeMethod("done", id) }
    }

    private fun play(id: String) {
        main.post {
            val f = file(id)
            if (!f.exists()) { done(id); return@post }
            try {
                player?.release()
                player = MediaPlayer().apply {
                    setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_ASSISTANT)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build()
                    )
                    setDataSource(f.path)
                    setOnCompletionListener { mp ->
                        mp.release()
                        if (player === mp) player = null
                        f.delete()
                        done(id)
                    }
                    setOnErrorListener { mp, _, _ ->
                        mp.release()
                        if (player === mp) player = null
                        f.delete()
                        done(id)
                        true
                    }
                    prepare()
                    start()
                }
            } catch (e: Exception) {
                f.delete()
                done(id)
            }
        }
    }

    private fun ensure(context: Context, then: () -> Unit) {
        appContext = context.applicationContext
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
                    // Rendering finished: now play it from the app.
                    override fun onDone(id: String) = play(id)
                    @Deprecated("Deprecated in Java")
                    override fun onError(id: String) = done(id)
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
            stopPlayer()
            val code = tts!!.synthesizeToFile(text, null, file(id), id)
            result.success(code == TextToSpeech.SUCCESS)
        }
    }

    private fun stopPlayer() {
        try { player?.stop() } catch (_: Exception) {}
        player?.release()
        player = null
    }

    fun stop() {
        tts?.stop()
        main.post { stopPlayer() }
    }
}
