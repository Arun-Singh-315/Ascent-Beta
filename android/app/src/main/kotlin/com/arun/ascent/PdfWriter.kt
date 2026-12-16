package com.arun.ascent

import android.content.Context
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import java.io.File

/// Writes a plain A4 PDF to the app's private cache: a photo, titles, rows
/// and paragraphs. Uses the phone's own fonts, so Hindi reads right.
object PdfWriter {
    private const val W = 595
    private const val H = 842
    private const val M = 44f
    private const val INK = 0xFF22302A.toInt()
    private const val SOFT = 0xFF57655E.toInt()
    private const val LINE = 0xFFE3E9E5.toInt()

    private fun ink(size: Float, color: Int, bold: Boolean = false) = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        textSize = size
        this.color = color
        typeface = Typeface.create(Typeface.SANS_SERIF, if (bold) Typeface.BOLD else Typeface.NORMAL)
    }

    fun write(c: Context, name: String, blocks: List<Map<String, Any?>>): String {
        val doc = PdfDocument()
        var n = 0
        var page: PdfDocument.Page? = null
        var y = M
        fun canvas(): Canvas = page!!.canvas
        fun turn() {
            page?.let { doc.finishPage(it) }
            page = doc.startPage(PdfDocument.PageInfo.Builder(W, H, ++n).create())
            y = M
        }
        fun room(h: Float) { if (y + h > H - M && y > M) turn() }
        fun lay(t: String, p: TextPaint, w: Int, end: Boolean = false) =
            StaticLayout.Builder.obtain(t, 0, t.length, p, w)
                .setLineSpacing(0f, 1.18f)
                .setAlignment(if (end) Layout.Alignment.ALIGN_OPPOSITE else Layout.Alignment.ALIGN_NORMAL)
                .build()
        fun draw(l: StaticLayout, x: Float, at: Float) {
            canvas().save()
            canvas().translate(x, at)
            l.draw(canvas())
            canvas().restore()
        }
        turn()
        val wide = (W - 2 * M).toInt()
        for (b in blocks) {
            val t = b["text"] as? String ?: ""
            when (b["kind"]) {
                "photo" -> {
                    val path = b["path"] as? String ?: ""
                    // A page needs about a thousand dots across, no more.
                    val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                    BitmapFactory.decodeFile(path, o)
                    var step = 1
                    while (o.outWidth / (step * 2) >= 900) step *= 2
                    val bmp = BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = step }) ?: continue
                    val h = (b["height"] as? Number)?.toFloat() ?: 210f
                    room(h + 16)
                    // Fills its box from the middle, like on screen.
                    val want = wide / h
                    val have = bmp.width.toFloat() / bmp.height
                    val cut = if (have > want) {
                        val w = (bmp.height * want).toInt()
                        Rect((bmp.width - w) / 2, 0, (bmp.width + w) / 2, bmp.height)
                    } else {
                        val hh = (bmp.width / want).toInt()
                        Rect(0, (bmp.height - hh) / 2, bmp.width, (bmp.height + hh) / 2)
                    }
                    canvas().drawBitmap(bmp, cut, RectF(M, y, M + wide, y + h), Paint(Paint.FILTER_BITMAP_FLAG))
                    bmp.recycle()
                    y += h + 18
                }
                "square" -> {
                    val bmp = BitmapFactory.decodeFile(b["path"] as? String ?: "") ?: continue
                    val side = 150f
                    room(side + 14)
                    y += 6
                    // No smoothing: the squares of a code stay square.
                    canvas().drawBitmap(bmp, null, RectF(M, y, M + side, y + side), Paint())
                    bmp.recycle()
                    y += side + 8
                }
                "title" -> { val l = lay(t, ink(26f, INK, true), wide); room(l.height.toFloat()); draw(l, M, y); y += l.height + 6 }
                "head" -> { val l = lay(t, ink(15f, INK, true), wide); room(l.height + 110f); y += 12; draw(l, M, y); y += l.height + 6 }
                "text" -> { val l = lay(t, ink(11.5f, SOFT), wide); room(l.height.toFloat()); draw(l, M, y); y += l.height + 6 }
                "row" -> {
                    val end = b["end"] as? String ?: ""
                    val sub = b["sub"] as? String
                    val r = if (end.isEmpty()) null else lay(end, ink(12f, INK, true), 130, end = true)
                    val w = if (r == null) wide else wide - 142
                    val a = lay(t, ink(12.5f, INK, b["strong"] == true), w)
                    val s = if (sub.isNullOrEmpty()) null else lay(sub, ink(10.5f, SOFT), w)
                    val h = maxOf(a.height + (s?.height ?: 0), r?.height ?: 0).toFloat()
                    room(h + 12)
                    draw(a, M, y + 5)
                    s?.let { draw(it, M, y + 5 + a.height) }
                    r?.let { draw(it, W - M - 130, y + 5) }
                    y += h + 11
                    canvas().drawLine(M, y, W - M, y, Paint().apply { color = LINE; strokeWidth = 1f })
                }
            }
        }
        doc.finishPage(page!!)
        val dir = File(c.cacheDir, "shared_pdf").apply { deleteRecursively(); mkdirs() }
        val f = File(dir, name.replace(Regex("[^\\p{L}\\p{M}\\p{N} ._-]"), "").trim().ifEmpty { "Trip" } + ".pdf")
        f.outputStream().use { doc.writeTo(it) }
        doc.close()
        return f.path
    }
}
