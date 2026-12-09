package com.clinicsystem.core.printing

/** A printer a [PrinterTransport] found on this machine (paired Bluetooth device, USB device, Windows printer, ...). */
data class DiscoveredPrinter(
    val kind: String,
    /** What [PrinterTransport.sendRaw]/[PrinterTransport.printPdf] need to reach it again. */
    val address: String,
    val name: String,
    val detail: String = "",
)

/**
 * One way the server machine can reach a printer. Like [com.clinicsystem.core.sms.SmsSender],
 * `:core` stays plain JVM: the network transport lives in `:api` (works everywhere), while the
 * Windows host adds installed printers and COM ports, and the Android host adds Bluetooth and USB,
 * each passing its own transports into `startServer`.
 *
 * Calls block (they do I/O) and are always made off the request thread.
 */
interface PrinterTransport {
    /** Stable id stored with each printer: "network", "system", "serial", "bluetooth", "usb". */
    val kind: String
    val labelAr: String
    val labelEn: String

    /** Whether [printPdf] works (A4/A5 documents); otherwise only raw receipt (ESC/POS) bytes can be sent. */
    val supportsPdf: Boolean get() = false

    fun discover(): List<DiscoveredPrinter> = emptyList()

    /** Sends ready-made printer bytes (ESC/POS for receipt printers). Throws with a readable message on failure. */
    fun sendRaw(address: String, bytes: ByteArray)

    /** Prints a PDF on [address]; [paper] is "A4" or "A5". */
    fun printPdf(address: String, pdf: ByteArray, paper: String, copies: Int) {
        throw UnsupportedOperationException("This kind of printer can only print receipts")
    }
}
