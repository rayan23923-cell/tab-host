package com.clinicsystem.core.printing

/** A 1-bit picture, rows packed 8 pixels per byte (most significant bit first), 1 = black. */
class MonoImage(val width: Int, val height: Int, val rows: ByteArray) {
    val bytesPerRow: Int get() = (width + 7) / 8

    companion object {
        /** Builds one from grey levels (0 black .. 255 white), [width] x [height], row by row. */
        fun fromGrey(width: Int, height: Int, grey: (x: Int, y: Int) -> Int, threshold: Int = 160): MonoImage {
            val bpr = (width + 7) / 8
            val out = ByteArray(bpr * height)
            for (y in 0 until height) {
                for (x in 0 until width) {
                    if (grey(x, y) < threshold) {
                        val i = y * bpr + (x shr 3)
                        out[i] = (out[i].toInt() or (0x80 ushr (x and 7))).toByte()
                    }
                }
            }
            return MonoImage(width, height, out)
        }
    }
}

/**
 * Draws PDF pages as pictures, so a receipt-sized PDF (pharmacy and cost receipts, labels) can
 * go to a receipt printer. Hosts provide it (PDFBox on Windows, Android's PdfRenderer).
 */
interface PdfRasterizer {
    /** Every page of [pdf], scaled to [widthPx] pixels wide. */
    fun render(pdf: ByteArray, widthPx: Int): List<MonoImage>
}
