package com.clinicsystem.api.printing

import com.clinicsystem.core.printing.DiscoveredPrinter
import com.clinicsystem.core.printing.PrinterTransport
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.Socket
import java.net.URI
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * Printers on the clinic network (Wi-Fi/Ethernet). Pure JVM, so it works on the Windows host and
 * inside the Android app alike.
 *
 * * Receipts: raw ESC/POS bytes to TCP port 9100 (what every network receipt printer listens on).
 * * Documents: an IPP Print-Job with `application/pdf` to port 631. IPP is used instead of also
 *   pushing the PDF to 9100 because a printer that can't read PDF answers IPP with an error,
 *   while on 9100 it would print pages of garbage.
 */
class NetworkPrinterTransport : PrinterTransport {
    override val kind = KIND
    override val labelAr = "طابعة شبكة (Wi-Fi / كيبل)"
    override val labelEn = "Network printer (Wi-Fi / cable)"
    override val supportsPdf = true

    override fun sendRaw(address: String, bytes: ByteArray) {
        val (host, port) = hostAndPort(address, RAW_PORT)
        try {
            Socket().use { socket ->
                socket.connect(InetSocketAddress(host, port), CONNECT_TIMEOUT_MS)
                socket.soTimeout = IO_TIMEOUT_MS
                socket.getOutputStream().apply {
                    write(bytes)
                    flush()
                }
                // Some printers drop the tail of the job if the connection closes the same instant.
                Thread.sleep(300)
            }
        } catch (e: java.io.IOException) {
            throw IllegalStateException("تعذر الوصول إلى الطابعة $host:$port (${e.message})", e)
        }
    }

    override fun printPdf(address: String, pdf: ByteArray, paper: String, copies: Int) {
        val url = ippHttpUrl(address)
        val body = Ipp.printJobRequest(
            printerUri = url.replaceFirst("http://", "ipp://"),
            jobName = "Azo Clinic",
            pdf = pdf,
            paper = paper,
            copies = copies,
        )
        val conn = (URI(url).toURL().openConnection() as HttpURLConnection).apply {
            requestMethod = "POST"
            doOutput = true
            connectTimeout = CONNECT_TIMEOUT_MS
            readTimeout = 60_000
            setRequestProperty("Content-Type", "application/ipp")
            setFixedLengthStreamingMode(body.size)
        }
        try {
            conn.outputStream.use { it.write(body) }
            if (conn.responseCode != 200) throw IllegalStateException("الطابعة رفضت الطلب (HTTP ${conn.responseCode})")
            val reply = conn.inputStream.use { it.readBytes() }
            Ipp.checkResponse(reply)
        } catch (e: java.io.IOException) {
            throw IllegalStateException("تعذر الوصول إلى الطابعة عبر IPP على $url (${e.message})", e)
        } finally {
            conn.disconnect()
        }
    }

    /** Looks for printers on every local /24 network: port 9100 (receipts) and 631 (IPP documents). */
    override fun discover(): List<DiscoveredPrinter> {
        val candidates = localSubnets().flatMap { prefix -> (1..254).map { "$prefix.$it" } }.distinct()
        if (candidates.isEmpty()) return emptyList()
        val pool = Executors.newFixedThreadPool(64)
        try {
            val futures = candidates.map { ip ->
                pool.submit(Callable {
                    val raw = isOpen(ip, RAW_PORT)
                    val ipp = isOpen(ip, IPP_PORT)
                    if (!raw && !ipp) null else Triple(ip, raw, ipp)
                })
            }
            return futures.mapNotNull { runCatching { it.get(10, TimeUnit.SECONDS) }.getOrNull() }.map { (ip, raw, ipp) ->
                val detail = listOfNotNull(if (raw) "إيصالات (9100)" else null, if (ipp) "مستندات PDF (IPP)" else null).joinToString(" · ")
                DiscoveredPrinter(kind = KIND, address = ip, name = "طابعة شبكة $ip", detail = detail)
            }
        } finally {
            pool.shutdownNow()
        }
    }

    private fun isOpen(ip: String, port: Int): Boolean = try {
        Socket().use { it.connect(InetSocketAddress(ip, port), 350) }
        true
    } catch (_: Exception) {
        false
    }

    private fun localSubnets(): List<String> = runCatching {
        NetworkInterface.getNetworkInterfaces().toList()
            .filter { it.isUp && !it.isLoopback }
            .flatMap { it.interfaceAddresses }
            .mapNotNull { a ->
                val ip = a.address as? Inet4Address ?: return@mapNotNull null
                if (ip.isLinkLocalAddress || a.networkPrefixLength < 16) return@mapNotNull null
                // Tailscale/VPN addresses (100.64.0.0/10) are not where a printer sits.
                val b = ip.address.map { it.toInt() and 0xff }
                if (b[0] == 100 && b[1] in 64..127) return@mapNotNull null
                "${b[0]}.${b[1]}.${b[2]}"
            }
    }.getOrDefault(emptyList()).distinct()

    companion object {
        const val KIND = "network"
        private const val RAW_PORT = 9100
        private const val IPP_PORT = 631
        private const val CONNECT_TIMEOUT_MS = 5_000
        private const val IO_TIMEOUT_MS = 30_000

        internal fun hostAndPort(address: String, defaultPort: Int): Pair<String, Int> {
            val a = address.trim().substringAfter("://").substringBefore('/')
            val host = a.substringBeforeLast(':', a)
            val port = if (a.contains(':')) a.substringAfterLast(':').toIntOrNull() ?: defaultPort else defaultPort
            require(host.isNotBlank()) { "عنوان الطابعة فارغ" }
            return host to port
        }

        /** "192.168.1.9" -> http://192.168.1.9:631/ipp/print; full ipp:// or http:// URLs are kept. */
        internal fun ippHttpUrl(address: String): String {
            val a = address.trim()
            if (a.startsWith("ipp://") || a.startsWith("http://")) {
                val u = URI(a.replaceFirst("ipp://", "http://"))
                val port = if (u.port > 0) u.port else IPP_PORT
                val path = u.rawPath?.takeIf { it.isNotBlank() } ?: "/ipp/print"
                return "http://${u.host}:$port$path"
            }
            val host = a.substringBefore(':')
            return "http://$host:$IPP_PORT/ipp/print"
        }
    }
}

/** Just enough of IPP/1.1 (RFC 8010) to send one PDF and read whether the printer accepted it. */
internal object Ipp {
    private const val OP_PRINT_JOB = 0x0002
    private const val TAG_OPERATION = 0x01
    private const val TAG_JOB = 0x02
    private const val TAG_END = 0x03
    private const val V_INTEGER = 0x21
    private const val V_KEYWORD = 0x44
    private const val V_URI = 0x45
    private const val V_CHARSET = 0x47
    private const val V_LANGUAGE = 0x48
    private const val V_MIME = 0x49
    private const val V_NAME = 0x42

    fun printJobRequest(printerUri: String, jobName: String, pdf: ByteArray, paper: String, copies: Int): ByteArray {
        val out = ByteArrayOutputStream(pdf.size + 512)
        val d = DataOutputStream(out)
        d.writeByte(1); d.writeByte(1) // version 1.1
        d.writeShort(OP_PRINT_JOB)
        d.writeInt(1) // request id
        d.writeByte(TAG_OPERATION)
        attr(d, V_CHARSET, "attributes-charset", "utf-8")
        attr(d, V_LANGUAGE, "attributes-natural-language", "en")
        attr(d, V_URI, "printer-uri", printerUri)
        attr(d, V_NAME, "requesting-user-name", "azo-clinic")
        attr(d, V_NAME, "job-name", jobName)
        attr(d, V_MIME, "document-format", "application/pdf")
        d.writeByte(TAG_JOB)
        d.writeByte(V_INTEGER)
        d.writeShort("copies".length); d.write("copies".toByteArray())
        d.writeShort(4); d.writeInt(copies.coerceIn(1, 20))
        attr(d, V_KEYWORD, "media", if (paper.equals("A5", true)) "iso_a5_148x210mm" else "iso_a4_210x297mm")
        d.writeByte(TAG_END)
        d.write(pdf)
        d.flush()
        return out.toByteArray()
    }

    private fun attr(d: DataOutputStream, tag: Int, name: String, value: String) {
        val v = value.toByteArray(Charsets.UTF_8)
        d.writeByte(tag)
        d.writeShort(name.length); d.write(name.toByteArray(Charsets.US_ASCII))
        d.writeShort(v.size); d.write(v)
    }

    fun checkResponse(reply: ByteArray) {
        if (reply.size < 4) throw IllegalStateException("ردّ غير مفهوم من الطابعة")
        val status = ((reply[2].toInt() and 0xff) shl 8) or (reply[3].toInt() and 0xff)
        if (status <= 0x00ff) return
        val reason = when (status) {
            0x040a -> "الطابعة لا تقبل ملفات PDF مباشرة"
            0x0400 -> "الطابعة رفضت الطلب"
            0x0507 -> "الطابعة متوقفة أو غير جاهزة"
            else -> "الطابعة رفضت المهمة"
        }
        throw IllegalStateException("$reason (IPP 0x${status.toString(16)})")
    }
}
