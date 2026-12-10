package com.clinicsystem.api.https

import java.io.BufferedInputStream
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.Socket
import java.net.SocketException
import java.security.KeyStore
import java.security.PrivateKey
import java.security.cert.X509Certificate
import java.util.concurrent.atomic.AtomicReference
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLServerSocket
import javax.net.ssl.SSLSocket
import kotlin.concurrent.thread
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("TlsProxy")

/**
 * HTTPS in front of the plain-HTTP server. Ktor's CIO engine (the one that runs on Android) has no TLS of its
 * own, so this terminates TLS with plain JDK sockets and forwards each connection to the HTTP port on loopback.
 *
 * Requests are forwarded one by one so each gets `X-Forwarded-For` (the real caller, which the server trusts
 * only from loopback, see ClientAddress.kt) and `X-Forwarded-Proto: https`; anything a client sent in those
 * headers itself is dropped. After a protocol switch (WebSocket) the bytes are passed through untouched.
 *
 * The certificate can be replaced while running ([updateCertificate]); new connections use the new one.
 */
class TlsProxy(
    private val port: Int,
    private val backendPort: Int,
    private val backendHost: String = "127.0.0.1",
) {
    private val context = AtomicReference<SSLContext?>(null)
    @Volatile private var serverSocket: SSLServerSocket? = null
    @Volatile private var running = false

    val isListening: Boolean get() = serverSocket?.isClosed == false

    fun updateCertificate(chain: List<X509Certificate>, key: PrivateKey) {
        val keyStore = KeyStore.getInstance(KeyStore.getDefaultType()).apply {
            load(null, null)
            setKeyEntry("server", key, CharArray(0), chain.toTypedArray())
        }
        val kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm()).apply { init(keyStore, CharArray(0)) }
        val ssl = SSLContext.getInstance("TLS").apply { init(kmf.keyManagers, null, null) }
        context.set(ssl)
        // A listening socket keeps the context it was made with; reopen it so new connections get the new one.
        if (running) restartListener()
    }

    @Synchronized
    fun start() {
        if (running) return
        running = true
        if (context.get() != null) restartListener()
    }

    @Synchronized
    fun stop() {
        running = false
        runCatching { serverSocket?.close() }
        serverSocket = null
    }

    @Synchronized
    private fun restartListener() {
        runCatching { serverSocket?.close() }
        val ssl = context.get() ?: return
        val socket = ssl.serverSocketFactory.createServerSocket() as SSLServerSocket
        socket.reuseAddress = true
        socket.bind(InetSocketAddress(port))
        serverSocket = socket
        thread(name = "https-accept-$port", isDaemon = true) { acceptLoop(socket) }
        logger.info("HTTPS listening on port {}", port)
    }

    private fun acceptLoop(socket: SSLServerSocket) {
        while (running && !socket.isClosed) {
            val client = try {
                socket.accept() as SSLSocket
            } catch (e: IOException) {
                if (!socket.isClosed) logger.warn("HTTPS accept failed: {}", e.message)
                continue
            }
            thread(name = "https-conn", isDaemon = true) { handle(client) }
        }
    }

    private fun handle(client: SSLSocket) {
        val clientIp = client.inetAddress.hostAddress
        client.use {
            try {
                client.soTimeout = 0
                client.startHandshake()
                Socket(backendHost, backendPort).use { backend ->
                    backend.tcpNoDelay = true
                    val down = thread(name = "https-down", isDaemon = true) {
                        try {
                            backend.getInputStream().copyTo(client.getOutputStream())
                        } catch (_: IOException) {
                        } finally {
                            runCatching { client.close() }
                        }
                    }
                    try {
                        forwardRequests(BufferedInputStream(client.getInputStream()), backend.getOutputStream(), clientIp)
                    } catch (_: IOException) {
                    } finally {
                        runCatching { backend.shutdownOutput() }
                    }
                    down.join()
                }
            } catch (e: SocketException) {
                // client went away
            } catch (e: IOException) {
                logger.debug("HTTPS connection from {} ended: {}", clientIp, e.message)
            }
        }
    }
}

private val DROPPED_HEADERS = setOf("x-forwarded-for", "x-forwarded-proto", "x-real-ip", "forwarded")

/**
 * Copies HTTP/1.1 requests from [input] to [output], rewriting each request head as described on [TlsProxy].
 * Bodies are passed through by Content-Length or chunked framing. Once a request asks for `Upgrade`, the rest
 * of the stream is copied as-is.
 */
internal fun forwardRequests(input: InputStream, output: OutputStream, clientIp: String) {
    while (true) {
        val head = readHead(input) ?: return
        val lines = head.split("\r\n")
        val rewritten = StringBuilder(lines[0]).append("\r\n")
        var contentLength = 0L
        var chunked = false
        var upgrade = false
        for (line in lines.drop(1)) {
            if (line.isEmpty()) continue
            val name = line.substringBefore(':').trim().lowercase()
            val value = line.substringAfter(':', "").trim()
            if (name in DROPPED_HEADERS) continue
            when (name) {
                "content-length" -> contentLength = value.toLongOrNull() ?: throw IOException("Bad Content-Length")
                "transfer-encoding" -> chunked = value.lowercase().contains("chunked")
                "upgrade" -> upgrade = true
            }
            rewritten.append(line).append("\r\n")
        }
        rewritten.append("X-Forwarded-For: ").append(clientIp).append("\r\n")
        rewritten.append("X-Forwarded-Proto: https\r\n\r\n")
        output.write(rewritten.toString().toByteArray(Charsets.ISO_8859_1))

        when {
            upgrade -> {
                output.flush()
                input.copyTo(output)
                return
            }
            chunked -> copyChunked(input, output)
            contentLength > 0 -> copyExactly(input, output, contentLength)
        }
        output.flush()
    }
}

/** The request line and headers up to the blank line, or null at a clean end of stream. */
private fun readHead(input: InputStream): String? {
    val buffer = ByteArrayOutputStream()
    var last4 = 0
    while (true) {
        val b = input.read()
        if (b < 0) {
            if (buffer.size() == 0) return null
            throw IOException("Connection closed inside a request head")
        }
        buffer.write(b)
        last4 = (last4 shl 8) or b
        if (last4 == 0x0d0a0d0a) {
            val bytes = buffer.toByteArray()
            return String(bytes, 0, bytes.size - 4, Charsets.ISO_8859_1)
        }
        if (buffer.size() > 64 * 1024) throw IOException("Request head too large")
    }
}

private fun copyExactly(input: InputStream, output: OutputStream, count: Long) {
    val buf = ByteArray(16 * 1024)
    var left = count
    while (left > 0) {
        val n = input.read(buf, 0, minOf(buf.size.toLong(), left).toInt())
        if (n < 0) throw IOException("Connection closed inside a request body")
        output.write(buf, 0, n)
        left -= n
    }
}

private fun readLine(input: InputStream): String {
    val sb = StringBuilder()
    while (true) {
        val b = input.read()
        if (b < 0) throw IOException("Connection closed inside a chunked body")
        if (b == '\n'.code) return sb.toString().trimEnd('\r')
        sb.append(b.toChar())
        if (sb.length > 8192) throw IOException("Chunk line too long")
    }
}

private fun copyChunked(input: InputStream, output: OutputStream) {
    while (true) {
        val sizeLine = readLine(input)
        output.write((sizeLine + "\r\n").toByteArray(Charsets.ISO_8859_1))
        val size = sizeLine.substringBefore(';').trim().toLong(16)
        if (size == 0L) {
            // trailers until the blank line
            while (true) {
                val trailer = readLine(input)
                output.write((trailer + "\r\n").toByteArray(Charsets.ISO_8859_1))
                if (trailer.isEmpty()) return
            }
        }
        copyExactly(input, output, size)
        val crlf = readLine(input)
        if (crlf.isNotEmpty()) throw IOException("Malformed chunk")
        output.write("\r\n".toByteArray())
    }
}
