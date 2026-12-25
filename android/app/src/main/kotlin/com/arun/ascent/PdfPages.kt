package com.arun.ascent

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.LoadParams
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import java.io.File
import java.util.UUID

/// Turns a ticket PDF into page pictures in the app's private cache, so the
/// on-phone text reader can read it. Dart deletes them right after.
object PdfPages {
    class Locked(val canAsk: Boolean) : Exception()

    private const val MAX_PAGES = 8
    private const val WIDTH = 1800

    private fun openDescriptor(c: Context, path: String): ParcelFileDescriptor {
        if (path.startsWith("content://") || path.startsWith("file://")) {
            return c.contentResolver.openFileDescriptor(Uri.parse(path), "r")
                ?: throw IllegalStateException("Could not open URI descriptor")
        }
        return ParcelFileDescriptor.open(File(path), ParcelFileDescriptor.MODE_READ_ONLY)
    }

    fun render(c: Context, path: String, password: String?): List<String> {
        val fd = openDescriptor(c, path)
        val canAsk = Build.VERSION.SDK_INT >= 35
        val pdf = try {
            if (canAsk && !password.isNullOrEmpty()) {
                PdfRenderer(fd, LoadParams.Builder().setPassword(password).build())
            } else PdfRenderer(fd)
        } catch (e: SecurityException) {
            fd.close()
            throw Locked(canAsk)
        } catch (e: Exception) {
            fd.close()
            throw e
        }
        val out = mutableListOf<String>()
        pdf.use {
            for (i in 0 until minOf(it.pageCount, MAX_PAGES)) {
                it.openPage(i).use { page ->
                    val h = (WIDTH.toLong() * page.height / page.width).toInt().coerceIn(1, 4000)
                    val bmp = Bitmap.createBitmap(WIDTH, h, Bitmap.Config.ARGB_8888)
                    bmp.eraseColor(Color.WHITE)
                    page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    val f = File(c.cacheDir, "ticket-${UUID.randomUUID()}.png")
                    f.outputStream().use { s -> bmp.compress(Bitmap.CompressFormat.PNG, 100, s) }
                    bmp.recycle()
                    out += f.path
                }
            }
        }
        return out
    }
}
