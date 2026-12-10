package com.clinichost.desktop

import com.clinicsystem.core.printing.DiscoveredPrinter
import com.clinicsystem.core.printing.PrinterTransport
import java.awt.print.PrinterJob
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.TimeUnit
import javax.print.DocFlavor
import javax.print.PrintService
import javax.print.PrintServiceLookup
import javax.print.SimpleDoc
import javax.print.attribute.HashPrintRequestAttributeSet
import javax.print.attribute.standard.Copies
import javax.print.attribute.standard.JobName
import javax.print.attribute.standard.MediaSizeName
import org.apache.pdfbox.Loader
import org.apache.pdfbox.printing.Orientation
import org.apache.pdfbox.printing.PDFPageable

/** The printers this PC's own system has (USB, network, or Bluetooth printers added in Windows settings). */
fun desktopPrinterTransports(): List<PrinterTransport> = listOf(SystemPrinterTransport(), SerialPrinterTransport())

/**
 * Printers installed in Windows (Settings > Printers & scanners), whatever cable they use.
 * Receipts are sent as raw ESC/POS through the spooler; for a USB receipt printer without its
 * own driver, adding it as a "Generic / Text Only" printer is enough. Documents (PDF) are drawn
 * by PDFBox through the printer's normal driver.
 */
class SystemPrinterTransport : PrinterTransport {
    override val kind = "system"
    override val labelAr = "طابعة مثبتة على الحاسبة (USB أو غيرها)"
    override val labelEn = "Printer installed on this PC (USB or other)"
    override val supportsPdf = true

    override fun discover(): List<DiscoveredPrinter> {
        val default = PrintServiceLookup.lookupDefaultPrintService()?.name
        return PrintServiceLookup.lookupPrintServices(null, null).map {
            DiscoveredPrinter(kind, it.name, it.name, if (it.name == default) "الطابعة الافتراضية في ويندوز" else "")
        }
    }

    override fun sendRaw(address: String, bytes: ByteArray) {
        val service = find(address)
        val attrs = HashPrintRequestAttributeSet().apply { add(JobName("Azo Clinic", null)) }
        service.createPrintJob().print(SimpleDoc(bytes, DocFlavor.BYTE_ARRAY.AUTOSENSE, null), attrs)
    }

    override fun printPdf(address: String, pdf: ByteArray, paper: String, copies: Int) {
        val service = find(address)
        Loader.loadPDF(pdf).use { doc ->
            val job = PrinterJob.getPrinterJob()
            job.printService = service
            job.jobName = "Azo Clinic"
            job.setPageable(PDFPageable(doc, Orientation.AUTO))
            val attrs = HashPrintRequestAttributeSet().apply {
                add(Copies(copies))
                add(if (paper.equals("A5", true)) MediaSizeName.ISO_A5 else MediaSizeName.ISO_A4)
            }
            job.print(attrs)
        }
    }

    private fun find(name: String): PrintService =
        PrintServiceLookup.lookupPrintServices(null, null).firstOrNull { it.name == name }
            ?: PrintServiceLookup.lookupPrintServices(null, null).firstOrNull { it.name.equals(name, ignoreCase = true) }
            ?: throw IllegalStateException("الطابعة \"$name\" غير موجودة في ويندوز، تأكد أنها مثبتة وموصولة")
}

/**
 * Receipt printers reached through a serial port: a Bluetooth printer paired in Windows gets an
 * outgoing COM port, and USB-serial printers show up the same way. On Linux the raw USB printer
 * device (/dev/usb/lp0) and Bluetooth rfcomm ports work the same.
 */
class SerialPrinterTransport : PrinterTransport {
    override val kind = "serial"
    override val labelAr = "بلوتوث / منفذ COM"
    override val labelEn = "Bluetooth / COM port"

    private val isWindows = System.getProperty("os.name").orEmpty().startsWith("Windows")

    override fun discover(): List<DiscoveredPrinter> =
        if (isWindows) windowsPorts() else unixPorts()

    override fun sendRaw(address: String, bytes: ByteArray) {
        val path = if (isWindows) "\\\\.\\" + address.trim().uppercase() else address.trim()
        try {
            FileOutputStream(path).use { out ->
                // Bluetooth SPP links are slow; small chunks keep cheap printers from losing data.
                var i = 0
                while (i < bytes.size) {
                    val n = minOf(1024, bytes.size - i)
                    out.write(bytes, i, n)
                    out.flush()
                    i += n
                    Thread.sleep(15)
                }
            }
        } catch (e: java.io.IOException) {
            throw IllegalStateException("تعذر فتح $address — تأكد أن الطابعة مشغلة ومقترنة (${e.message})", e)
        }
    }

    private fun windowsPorts(): List<DiscoveredPrinter> {
        val bluetooth = bluetoothPortNames()
        val text = runCatching {
            val p = ProcessBuilder("reg", "query", "HKLM\\HARDWARE\\DEVICEMAP\\SERIALCOMM").redirectErrorStream(true).start()
            p.waitFor(5, TimeUnit.SECONDS)
            p.inputStream.bufferedReader().readText()
        }.getOrDefault("")
        return Regex("""(\S+)\s+REG_SZ\s+(COM\d+)""").findAll(text).map { m ->
            val port = m.groupValues[2]
            val isBt = m.groupValues[1].contains("BthModem", true) || port in bluetooth
            DiscoveredPrinter(kind, port, if (isBt) "$port (بلوتوث)" else port, if (isBt) "منفذ بلوتوث — اختر المنفذ الصادر (Outgoing)" else "منفذ تسلسلي")
        }.distinctBy { it.address }.sortedBy { it.address.removePrefix("COM").toIntOrNull() ?: 0 }.toList()
    }

    /** COM ports Windows created for paired Bluetooth devices (best effort, via WMI). */
    private fun bluetoothPortNames(): Set<String> = runCatching {
        val p = ProcessBuilder(
            "powershell", "-NoProfile", "-Command",
            "Get-CimInstance Win32_SerialPort | Where-Object { \$_.PNPDeviceID -like 'BTHENUM*' } | ForEach-Object { \$_.DeviceID }",
        ).redirectErrorStream(true).start()
        p.waitFor(8, TimeUnit.SECONDS)
        p.inputStream.bufferedReader().readLines().map { it.trim() }.filter { it.startsWith("COM") }.toSet()
    }.getOrDefault(emptySet())

    private fun unixPorts(): List<DiscoveredPrinter> {
        val candidates = (File("/dev/usb").listFiles()?.filter { it.name.startsWith("lp") }.orEmpty()) +
            (File("/dev").listFiles()?.filter { it.name.startsWith("rfcomm") || it.name.startsWith("ttyUSB") || it.name.startsWith("ttyACM") }.orEmpty())
        return candidates.map { DiscoveredPrinter(kind, it.absolutePath, it.name, if (it.name.startsWith("lp")) "طابعة USB" else "منفذ تسلسلي") }
    }
}

/** Draws receipt-sized PDFs for receipt printers (PDFBox). */
class PdfBoxRasterizer : com.clinicsystem.core.printing.PdfRasterizer {
    override fun render(pdf: ByteArray, widthPx: Int): List<com.clinicsystem.core.printing.MonoImage> =
        Loader.loadPDF(pdf).use { doc ->
            val renderer = org.apache.pdfbox.rendering.PDFRenderer(doc)
            (0 until doc.numberOfPages).map { i ->
                val box = doc.getPage(i).mediaBox
                val scale = widthPx / box.width
                val img = renderer.renderImage(i, scale, org.apache.pdfbox.rendering.ImageType.GRAY)
                val raster = img.raster
                com.clinicsystem.core.printing.MonoImage.fromGrey(img.width, img.height, { x, y -> raster.getSample(x, y, 0) })
            }
        }
}
