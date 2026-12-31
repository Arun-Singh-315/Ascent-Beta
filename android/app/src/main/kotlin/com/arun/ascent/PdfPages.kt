package com.arun.ascent

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.LoadParams
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import androidx.annotation.RequiresApi
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.encryption.InvalidPasswordException
import com.tom_roush.pdfbox.text.PDFTextStripper
import java.io.File
import java.io.IOException
import java.util.UUID

/// Isolates API-35-only [LoadParams] so ART/R8 never fails verifying
/// [PdfPages] on Android 7–14 (`minSdk = 24`).
@RequiresApi(Build.VERSION_CODES.VANILLA_ICE_CREAM)
private object PdfRendererApi35 {
    fun openWithPassword(fd: ParcelFileDescriptor, password: String): PdfRenderer =
        PdfRenderer(fd, LoadParams.Builder().setPassword(password).build())
}

/// Turns a ticket PDF into page pictures in the app's private cache, so the
/// on-phone text reader can read it. Dart deletes them right after.
object PdfPages {
    class Locked(val canAsk: Boolean) : Exception()

    private const val MAX_PAGES = 8
    private const val WIDTH = 1800

    /// Extracts exact vector text from a digital PDF in visual row order
    /// (`sortByPosition = true`), avoiding slow/error-prone OCR on e-tickets.
    fun extractText(c: Context, path: String, password: String?): String {
        PDFBoxResourceLoader.init(c.applicationContext)
        val (fd, tempSrc) = openSeekable(c, path)
        var doc: PDDocument? = null
        try {
            val file = tempSrc ?: File(path)
            doc = try {
                if (!password.isNullOrEmpty()) {
                    PDDocument.load(file, password)
                } else {
                    PDDocument.load(file)
                }
            } catch (_: InvalidPasswordException) {
                throw Locked(canAsk = true)
            }
            val stripper = PDFTextStripper().apply {
                sortByPosition = true
                startPage = 1
                endPage = minOf(doc.numberOfPages, MAX_PAGES)
            }
            return stripper.getText(doc)?.trim() ?: ""
        } finally {
            try { doc?.close() } catch (_: Throwable) {}
            try { fd.close() } catch (_: Throwable) {}
            tempSrc?.delete()
        }
    }

    private fun openSeekable(c: Context, path: String): Pair<ParcelFileDescriptor, File?> {
        if (path.startsWith("content://") || path.startsWith("file://")) {
            val uri = Uri.parse(path)
            val direct = try {
                c.contentResolver.openFileDescriptor(uri, "r")
            } catch (_: Exception) {
                null
            }
            if (direct != null && direct.statSize >= 0L) {
                return direct to null
            }
            direct?.close()
            // Cloud/pipe providers (Drive, Gmail, WhatsApp) may return a
            // non-seekable descriptor; copy to a seekable temp cache file.
            val tmp = File(c.cacheDir, "pdf-src-${UUID.randomUUID()}.pdf")
            try {
                c.contentResolver.openInputStream(uri)?.use { input ->
                    tmp.outputStream().use { output -> input.copyTo(output) }
                } ?: throw IOException("Could not read PDF stream")
                val fd = ParcelFileDescriptor.open(tmp, ParcelFileDescriptor.MODE_READ_ONLY)
                return fd to tmp
            } catch (t: Throwable) {
                tmp.delete()
                throw t
            }
        }
        return ParcelFileDescriptor.open(File(path), ParcelFileDescriptor.MODE_READ_ONLY) to null
    }

    fun render(c: Context, path: String, password: String?): List<String> {
        val (fd, tempSrc) = openSeekable(c, path)
        val canAsk = Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM
        val out = mutableListOf<String>()
        var pdf: PdfRenderer? = null
        try {
            pdf = try {
                if (canAsk && !password.isNullOrEmpty()) {
                    PdfRendererApi35.openWithPassword(fd, password)
                } else {
                    PdfRenderer(fd)
                }
            } catch (_: SecurityException) {
                throw Locked(canAsk)
            }
            for (i in 0 until minOf(pdf.pageCount, MAX_PAGES)) {
                pdf.openPage(i).use { page ->
                    val pw = page.width
                    val ph = page.height
                    if (pw <= 0 || ph <= 0) return@use
                    val h = (WIDTH.toLong() * ph / pw).toInt().coerceIn(1, 4000)
                    val bmp = Bitmap.createBitmap(WIDTH, h, Bitmap.Config.ARGB_8888)
                    try {
                        bmp.eraseColor(Color.WHITE)
                        page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        val f = File(c.cacheDir, "ticket-${UUID.randomUUID()}.png")
                        f.outputStream().use { s -> bmp.compress(Bitmap.CompressFormat.PNG, 100, s) }
                        out += f.path
                    } finally {
                        bmp.recycle()
                    }
                }
            }
            return out
        } catch (t: Throwable) {
            for (p in out) File(p).delete()
            throw t
        } finally {
            try { pdf?.close() } catch (_: Throwable) {}
            try { fd.close() } catch (_: Throwable) {}
            tempSrc?.delete()
        }
    }
}
