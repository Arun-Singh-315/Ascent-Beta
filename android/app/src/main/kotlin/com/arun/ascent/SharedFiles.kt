package com.arun.ascent

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import android.widget.Toast
import java.io.File

/// "Share, Ascent" from any app lands here. The files are copied while the
/// other app still allows it, then the Ascent that is already open gets them.
/// Without this step Android opens a second Ascent beside the first, and the
/// two crash over the one Flutter engine.
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) {
            startActivity(
                SharedFiles.copied(this, intent).addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                ),
            )
        }
        finish()
    }
}

object SharedFiles {
    /// Whether the app is listening for shares yet, and the one that came
    /// while it was still starting.
    private var listening = false
    private var waiting: Intent? = null

    fun isShare(intent: Intent) =
        intent.action == Intent.ACTION_SEND || intent.action == Intent.ACTION_SEND_MULTIPLE

    /// Keeps [intent] until [ready] when the app can't take it yet.
    fun hold(intent: Intent): Boolean {
        if (listening || !isShare(intent)) return false
        waiting = intent
        return true
    }

    fun ready(): Intent? {
        listening = true
        return waiting.also { waiting = null }
    }

    private const val MAX_FILES = 12
    private const val MAX_BYTES = 12L * 1024 * 1024

    /// The same share, pointing at private copies and at Ascent's own screen.
    /// A file that can't be read is left out.
    fun copied(context: Context, intent: Intent): Intent {
        val uris = try { streams(intent) } catch (_: Exception) { emptyList() }
        val text = intent.getStringExtra(Intent.EXTRA_TEXT)
        val copies = ArrayList(uris.take(MAX_FILES).mapNotNull { copy(context, it) })
        if (copies.isEmpty() && text.isNullOrBlank()) {
            Toast.makeText(context, "That file couldn't be opened. Try sharing it again.", Toast.LENGTH_LONG).show()
            return plain(context)
        }
        return Intent(if (copies.size > 1) Intent.ACTION_SEND_MULTIPLE else Intent.ACTION_SEND)
            .setClass(context, MainActivity::class.java)
            .apply {
                when {
                    copies.size > 1 -> { type = "*/*"; putParcelableArrayListExtra(Intent.EXTRA_STREAM, copies) }
                    copies.size == 1 -> {
                        // One named type, so a "*/*" share still reads as a photo or PDF.
                        val end = copies.first().path.orEmpty().substringAfterLast('.', "").lowercase()
                        type = MimeTypeMap.getSingleton().getMimeTypeFromExtension(end) ?: intent.type ?: "*/*"
                        putExtra(Intent.EXTRA_STREAM, copies.first())
                    }
                    else -> { type = "text/plain"; putExtra(Intent.EXTRA_TEXT, text) }
                }
            }
    }

    /// What Ascent's main screen may open with: a share only from
    /// [ShareActivity], and only once (not again from recents).
    fun safe(context: Context, intent: Intent): Intent {
        if (!isShare(intent)) return intent
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return plain(context)
        val own = File(context.cacheDir, "shared").canonicalPath + File.separator
        val ok = try {
            // Android can replay an old share with nothing left in it.
            val from = streams(intent)
            (from.isNotEmpty() || !intent.getStringExtra(Intent.EXTRA_TEXT).isNullOrBlank()) && from.all { it.scheme == "file" && File(it.path.orEmpty()).canonicalPath.startsWith(own) }
        } catch (_: Exception) { false }
        return if (ok) intent else plain(context)
    }

    fun plain(context: Context) =
        Intent(Intent.ACTION_MAIN).setClass(context, MainActivity::class.java).addCategory(Intent.CATEGORY_LAUNCHER)

    @Suppress("DEPRECATION")
    private fun streams(intent: Intent): List<Uri> {
        val typed = Build.VERSION.SDK_INT >= 33
        return if (intent.action == Intent.ACTION_SEND) {
            listOfNotNull(
                if (typed) intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                else intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM),
            )
        } else {
            (if (typed) intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
            else intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)).orEmpty()
        }
    }

    private fun copy(context: Context, uri: Uri): Uri? = try {
        // Only what another app hands over, never a path into Ascent itself.
        if (uri.scheme != "content") null else {
            val dir = File(context.cacheDir, "shared").apply { mkdirs() }
            val day = System.currentTimeMillis() - 24 * 3600 * 1000
            dir.listFiles()?.filter { it.lastModified() < day }?.forEach { it.deleteRecursively() }
            // A folder each, so two files with one name both fit.
            val own = File(dir, "${System.nanoTime()}").apply { mkdirs() }
            val out = File(own, name(context, uri))
            val fits = context.contentResolver.openInputStream(uri)?.use { from ->
                out.outputStream().use { to ->
                    val part = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val n = from.read(part)
                        if (n < 0) break
                        total += n
                        if (total > MAX_BYTES) break
                        to.write(part, 0, n)
                    }
                    total in 1..MAX_BYTES
                }
            } ?: false
            if (fits) Uri.fromFile(out) else { own.deleteRecursively(); null }
        }
    } catch (_: Exception) { null }

    /// The file's own name, with an ending that matches what it is.
    private fun name(context: Context, uri: Uri): String {
        val shown = try {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
        } catch (_: Exception) { null }
        val clean = (shown ?: "ticket").replace(Regex("[^A-Za-z0-9._ -]"), "_").takeLast(80)
        if (clean.contains(Regex("\\.[A-Za-z0-9]{2,4}$"))) return clean
        val end = MimeTypeMap.getSingleton().getExtensionFromMimeType(context.contentResolver.getType(uri))
        return if (end == null) clean else "$clean.$end"
    }
}
