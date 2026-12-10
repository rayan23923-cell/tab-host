package com.clinicsystem.api.printing

import com.clinicsystem.core.printing.DiscoveredPrinter
import com.clinicsystem.core.printing.MonoImage
import com.clinicsystem.core.printing.PdfRasterizer
import com.clinicsystem.core.printing.PrinterTransport
import java.io.ByteArrayOutputStream
import java.io.File
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.slf4j.LoggerFactory

const val ROLE_RECEIPT = "receipt"
const val ROLE_DOCUMENT = "document"
const val FORMAT_ESCPOS = "escpos"
const val FORMAT_PDF = "pdf"

/** A printer the server machine prints on, as the clinic set it up. */
@Serializable
data class ServerPrinter(
    val id: String = "",
    val name: String,
    /** [PrinterTransport.kind] that reaches it. */
    val kind: String,
    val address: String,
    /** [ROLE_RECEIPT] (thermal paper, ESC/POS) or [ROLE_DOCUMENT] (A4/A5 PDF). */
    val role: String = ROLE_RECEIPT,
    /** Receipt paper width in mm (58 or 80); the browser draws the receipt to fit it. */
    val paperWidth: Int = 80,
    /** Blank lines fed after a receipt before the cut, so the end isn't torn off. */
    val feedLines: Int = 3,
)

@Serializable
data class PrinterSettings(
    val printers: List<ServerPrinter> = emptyList(),
    val defaultReceiptId: String? = null,
    val defaultDocumentId: String? = null,
)

@Serializable
data class PrintJobRecord(
    val id: String,
    val at: String,
    val printerId: String?,
    val printerName: String,
    val title: String,
    val ok: Boolean,
    val message: String? = null,
    val by: String? = null,
)

class NoPrinterException(message: String) : RuntimeException(message)

/**
 * Prints on the printers attached to the server machine, for the browser version of the app
 * (which can't reach a USB/Bluetooth printer itself) and any other client that chooses to.
 *
 * Settings live in `printers.json` next to the database, so they travel with backups of that
 * folder and survive updates. Jobs are sent right away, one at a time per printer.
 */
class PrintService(
    private val dataDir: File,
    transports: List<PrinterTransport>,
    private val rasterizer: PdfRasterizer? = null,
) {
    private val logger = LoggerFactory.getLogger(PrintService::class.java)
    private val json = Json { ignoreUnknownKeys = true; prettyPrint = true; encodeDefaults = true }
    private val file = File(dataDir, "printers.json")
    private val locks = ConcurrentHashMap<String, Any>()
    private val recent = ArrayDeque<PrintJobRecord>()
    private val listeners = CopyOnWriteArrayList<() -> Unit>()

    /** Network printing always works; hosts add what their machine can do (see [PrinterTransport]). */
    val transports: List<PrinterTransport> =
        (listOf<PrinterTransport>(NetworkPrinterTransport()) + transports).distinctBy { it.kind }

    @Volatile
    private var current: PrinterSettings = load()

    fun settings(): PrinterSettings = current

    fun recentJobs(): List<PrintJobRecord> = synchronized(recent) { recent.toList() }

    /** Called (on any thread) whenever printers or the job list change, so a host screen can refresh. */
    fun addListener(listener: () -> Unit) { listeners += listener }
    fun removeListener(listener: () -> Unit) { listeners -= listener }

    fun transport(kind: String): PrinterTransport? = transports.firstOrNull { it.kind == kind }

    fun discover(kind: String?): List<DiscoveredPrinter> =
        transports.filter { kind == null || it.kind == kind }.flatMap { t ->
            runCatching { t.discover() }.onFailure { logger.warn("Printer discovery ({}) failed: {}", t.kind, it.message) }.getOrDefault(emptyList())
        }

    @Synchronized
    fun savePrinter(printer: ServerPrinter): ServerPrinter {
        require(printer.name.isNotBlank()) { "اسم الطابعة مطلوب" }
        require(printer.address.isNotBlank()) { "عنوان الطابعة مطلوب" }
        require(transport(printer.kind) != null) { "نوع الاتصال ${printer.kind} غير متاح على هذا السيرفر" }
        require(printer.role == ROLE_RECEIPT || printer.role == ROLE_DOCUMENT) { "دور الطابعة غير معروف" }
        if (printer.role == ROLE_DOCUMENT) {
            require(transport(printer.kind)!!.supportsPdf) { "هذا النوع من الاتصال يطبع الإيصالات الحرارية فقط" }
        }
        val saved = printer.copy(
            id = printer.id.ifBlank { UUID.randomUUID().toString().take(8) },
            paperWidth = if (printer.paperWidth <= 60) 58 else 80,
            feedLines = printer.feedLines.coerceIn(0, 12),
        )
        val others = current.printers.filterNot { it.id == saved.id }
        var next = current.copy(printers = others + saved)
        // The first printer of each kind becomes the default, so nothing else has to be set.
        if (saved.role == ROLE_RECEIPT && next.printers.none { it.id == next.defaultReceiptId && it.role == ROLE_RECEIPT }) next = next.copy(defaultReceiptId = saved.id)
        if (saved.role == ROLE_DOCUMENT && next.printers.none { it.id == next.defaultDocumentId && it.role == ROLE_DOCUMENT }) next = next.copy(defaultDocumentId = saved.id)
        // A printer that changed role can't stay the default of its old role.
        if (saved.role != ROLE_RECEIPT && next.defaultReceiptId == saved.id) next = next.copy(defaultReceiptId = next.printers.firstOrNull { it.role == ROLE_RECEIPT }?.id)
        if (saved.role != ROLE_DOCUMENT && next.defaultDocumentId == saved.id) next = next.copy(defaultDocumentId = next.printers.firstOrNull { it.role == ROLE_DOCUMENT }?.id)
        store(next)
        return saved
    }

    @Synchronized
    fun deletePrinter(id: String) {
        val printers = current.printers.filterNot { it.id == id }
        store(
            PrinterSettings(
                printers = printers,
                defaultReceiptId = current.defaultReceiptId.takeIf { it != id } ?: printers.firstOrNull { it.role == ROLE_RECEIPT }?.id,
                defaultDocumentId = current.defaultDocumentId.takeIf { it != id } ?: printers.firstOrNull { it.role == ROLE_DOCUMENT }?.id,
            ),
        )
    }

    @Synchronized
    fun setDefault(role: String, id: String?) {
        if (id != null) require(current.printers.any { it.id == id && it.role == role }) { "الطابعة غير موجودة" }
        store(if (role == ROLE_DOCUMENT) current.copy(defaultDocumentId = id) else current.copy(defaultReceiptId = id))
    }

    /** The printer a job of [role] goes to: [printerId] when given, else that role's default. */
    fun resolve(role: String, printerId: String?): ServerPrinter {
        val s = current
        if (!printerId.isNullOrBlank()) {
            return s.printers.firstOrNull { it.id == printerId } ?: throw NoPrinterException("الطابعة المختارة لم تعد موجودة على السيرفر")
        }
        val defaultId = if (role == ROLE_DOCUMENT) s.defaultDocumentId else s.defaultReceiptId
        return s.printers.firstOrNull { it.id == defaultId }
            ?: s.printers.firstOrNull { it.role == role }
            ?: throw NoPrinterException(
                if (role == ROLE_DOCUMENT) "لا توجد طابعة مستندات (A4/A5) معرّفة على السيرفر" else "لا توجد طابعة إيصالات معرّفة على السيرفر",
            )
    }

    /** Sends one job. Always records it in the recent list; throws with a readable message on failure. */
    fun print(
        role: String,
        printerId: String?,
        format: String,
        data: ByteArray,
        paper: String = "A4",
        copies: Int = 1,
        title: String = "",
        by: String? = null,
    ): PrintJobRecord {
        var printer: ServerPrinter? = null
        try {
            require(data.isNotEmpty()) { "لا يوجد محتوى للطباعة" }
            printer = resolve(role, printerId)
            val transport = transport(printer.kind) ?: throw IllegalStateException("نوع الاتصال ${printer.kind} غير متاح على هذا السيرفر")
            synchronized(locks.getOrPut(printer.id) { Any() }) {
                when {
                    // A receipt-sized PDF for a receipt printer: drawn here and sent as ESC/POS.
                    format == FORMAT_PDF && printer.role == ROLE_RECEIPT -> {
                        val r = rasterizer ?: throw IllegalStateException("هذا السيرفر لا يستطيع تحويل PDF لطابعة الإيصالات")
                        val dots = if (printer.paperWidth <= 60) 384 else 512
                        val pages = r.render(data, dots)
                        if (pages.isEmpty()) throw IllegalStateException("ملف PDF فارغ")
                        val bytes = EscPos.receipt(pages, printer.feedLines)
                        repeat(copies.coerceIn(1, 20)) { transport.sendRaw(printer.address, bytes) }
                    }
                    format == FORMAT_PDF -> {
                        if (!transport.supportsPdf) throw IllegalStateException("الطابعة ${printer.name} تطبع الإيصالات فقط")
                        transport.printPdf(printer.address, data, paper, copies.coerceIn(1, 20))
                    }
                    else -> repeat(copies.coerceIn(1, 20)) { transport.sendRaw(printer.address, data) }
                }
            }
            return record(printer, title, ok = true, message = null, by = by)
        } catch (e: Exception) {
            logger.warn("Print job '{}' failed: {}", title, e.message)
            record(printer, title, ok = false, message = e.message ?: e.toString(), by = by)
            throw e
        }
    }

    /** A short page that shows the printer and the connection work. */
    fun testPrint(id: String, by: String?): PrintJobRecord {
        val printer = current.printers.firstOrNull { it.id == id } ?: throw NoPrinterException("الطابعة غير موجودة")
        val now = LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm"))
        return if (printer.role == ROLE_DOCUMENT) {
            print(ROLE_DOCUMENT, id, FORMAT_PDF, TestPages.pdf(printer.name, now), "A4", 1, "Test page", by)
        } else {
            print(ROLE_RECEIPT, id, FORMAT_ESCPOS, TestPages.receipt(printer.name, now, printer.feedLines), "", 1, "Test page", by)
        }
    }

    private fun record(printer: ServerPrinter?, title: String, ok: Boolean, message: String?, by: String?): PrintJobRecord {
        val rec = PrintJobRecord(
            id = UUID.randomUUID().toString().take(8),
            at = LocalDateTime.now().format(DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss")),
            printerId = printer?.id,
            printerName = printer?.name ?: "-",
            title = title.ifBlank { "طباعة" },
            ok = ok,
            message = message,
            by = by,
        )
        synchronized(recent) {
            recent.addFirst(rec)
            while (recent.size > 30) recent.removeLast()
        }
        notifyListeners()
        return rec
    }

    private fun load(): PrinterSettings = try {
        if (file.exists()) json.decodeFromString(PrinterSettings.serializer(), file.readText()) else PrinterSettings()
    } catch (e: Exception) {
        logger.warn("printers.json could not be read, starting with no printers: {}", e.message)
        PrinterSettings()
    }

    private fun store(next: PrinterSettings) {
        dataDir.mkdirs()
        val tmp = File(dataDir, "printers.json.tmp")
        tmp.writeText(json.encodeToString(PrinterSettings.serializer(), next))
        if (!tmp.renameTo(file)) {
            file.delete()
            tmp.renameTo(file)
        }
        current = next
        notifyListeners()
    }

    private fun notifyListeners() = listeners.forEach { runCatching { it() } }
}

/**
 * The print service of the server running in this process, so the host's own screens (the
 * Android Clinic Host dashboard) can show and change printers without going through HTTP.
 */
object PrintCenter {
    @Volatile
    var service: PrintService? = null
        internal set
}

/** ESC/POS for pictures: GS v 0 raster in strips (no line-spacing gaps), then feed and cut. */
internal object EscPos {
    fun receipt(pages: List<MonoImage>, feedLines: Int): ByteArray {
        val out = ByteArrayOutputStream()
        out.write(byteArrayOf(0x1b, 0x40)) // init
        out.write(byteArrayOf(0x1b, 0x61, 1)) // center
        for (page in pages) {
            val bpr = page.bytesPerRow
            var y = 0
            while (y < page.height) {
                val h = minOf(128, page.height - y)
                out.write(byteArrayOf(0x1d, 0x76, 0x30, 0, (bpr and 0xff).toByte(), (bpr shr 8).toByte(), (h and 0xff).toByte(), (h shr 8).toByte()))
                out.write(page.rows, y * bpr, h * bpr)
                y += h
            }
        }
        out.write(byteArrayOf(0x1b, 0x64, feedLines.coerceIn(0, 12).toByte()))
        out.write(byteArrayOf(0x1d, 0x56, 0x42, 0x00)) // cut
        return out.toByteArray()
    }
}

internal object TestPages {
    fun receipt(printerName: String, time: String, feedLines: Int = 4): ByteArray {
        val out = ByteArrayOutputStream()
        fun b(vararg v: Int) = v.forEach { out.write(it) }
        fun t(s: String) = out.write(s.toByteArray(Charsets.US_ASCII))
        b(0x1b, 0x40) // init
        b(0x1b, 0x61, 1) // center
        b(0x1d, 0x21, 0x11); t("AZO CLINIC\n"); b(0x1d, 0x21, 0x00)
        t("Server print test\n")
        t("--------------------------------\n")
        t(ascii(printerName) + "\n")
        t("$time\n")
        t("OK\n")
        b(0x1b, 0x64, feedLines.coerceIn(0, 12)) // blank space before the cut
        b(0x1d, 0x56, 0x42, 0x00) // cut
        return out.toByteArray()
    }

    fun pdf(printerName: String, time: String): ByteArray {
        val lines = listOf("Azo Clinic", "Server print test", ascii(printerName), time, "The printer is connected to the clinic server.")
        val content = buildString {
            append("BT /F1 28 Tf 72 760 Td (").append(esc(lines[0])).append(") Tj ET\n")
            lines.drop(1).forEachIndexed { i, l -> append("BT /F1 14 Tf 72 ${720 - i * 24} Td (").append(esc(l)).append(") Tj ET\n") }
            append("0.2 w 72 740 m 523 740 l S\n")
        }
        val objects = listOf(
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            "<< /Length ${content.length} >>\nstream\n${content}endstream",
        )
        val sb = StringBuilder("%PDF-1.4\n")
        val offsets = mutableListOf<Int>()
        objects.forEachIndexed { i, o ->
            offsets += sb.length
            sb.append("${i + 1} 0 obj\n").append(o).append("\nendobj\n")
        }
        val xref = sb.length
        sb.append("xref\n0 ${objects.size + 1}\n0000000000 65535 f \n")
        offsets.forEach { sb.append(String.format("%010d 00000 n \n", it)) }
        sb.append("trailer\n<< /Size ${objects.size + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n")
        return sb.toString().toByteArray(Charsets.ISO_8859_1)
    }

    private fun ascii(s: String) = s.filter { it.code in 32..126 }.ifBlank { "printer" }
    private fun esc(s: String) = s.replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
}
