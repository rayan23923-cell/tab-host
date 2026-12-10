package com.clinicsystem.api.https

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class TlsProxyForwardTest {

    private fun forward(raw: String, ip: String = "192.168.1.50"): String {
        val out = ByteArrayOutputStream()
        forwardRequests(ByteArrayInputStream(raw.toByteArray(Charsets.ISO_8859_1)), out, ip)
        return out.toString(Charsets.ISO_8859_1)
    }

    @Test
    fun `adds the caller address to every request on a kept-alive connection`() {
        val result = forward(
            "GET /a HTTP/1.1\r\nHost: x\r\n\r\n" +
                "POST /b HTTP/1.1\r\nHost: x\r\nContent-Length: 5\r\n\r\nhello" +
                "GET /c HTTP/1.1\r\nHost: x\r\n\r\n",
        )
        assertEquals(3, Regex("X-Forwarded-For: 192.168.1.50\r\n").findAll(result).count())
        assertEquals(3, Regex("X-Forwarded-Proto: https\r\n").findAll(result).count())
        assertTrue(result.contains("X-Forwarded-Proto: https\r\n\r\nhelloGET /c HTTP/1.1\r\n"))
    }

    @Test
    fun `drops forwarding headers the client tried to set itself`() {
        val result = forward("GET / HTTP/1.1\r\nHost: x\r\nX-Forwarded-For: 1.2.3.4\r\nx-real-ip: 5.6.7.8\r\n\r\n")
        assertFalse(result.contains("1.2.3.4"))
        assertFalse(result.contains("5.6.7.8"))
        assertTrue(result.contains("X-Forwarded-For: 192.168.1.50"))
    }

    @Test
    fun `passes chunked bodies through and keeps reading the next request`() {
        val body = "4\r\nWiki\r\n5;ext=1\r\npedia\r\n0\r\n\r\n"
        val result = forward(
            "POST /up HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n$body" +
                "GET /next HTTP/1.1\r\n\r\n",
        )
        assertTrue(result.contains("X-Forwarded-Proto: https\r\n\r\n$body"))
        assertTrue(result.endsWith("GET /next HTTP/1.1\r\nX-Forwarded-For: 192.168.1.50\r\nX-Forwarded-Proto: https\r\n\r\n"))
    }

    @Test
    fun `after an upgrade the rest is copied untouched`() {
        val frames = "\u0081\u0005hello GET /not-a-request HTTP/1.1\r\n\r\n"
        val result = forward("GET /ws HTTP/1.1\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n$frames")
        assertTrue(result.endsWith("X-Forwarded-Proto: https\r\n\r\n$frames"))
        assertEquals(1, Regex("X-Forwarded-For").findAll(result).count())
    }

    @Test
    fun `rejects a body cut short`() {
        assertFailsWith<java.io.IOException> { forward("POST / HTTP/1.1\r\nContent-Length: 10\r\n\r\nabc") }
    }

    @Test
    fun `duckdns accepts the short or the full name`() {
        assertEquals("azoclinic-local", DuckDns("azoclinic-local", "t").subdomain)
        assertEquals("azoclinic-local", DuckDns("AzoClinic-Local.duckdns.org.", "t").subdomain)
        assertEquals("azoclinic-local.duckdns.org", DuckDns("azoclinic-local", "t").fullName)
        assertFailsWith<IllegalArgumentException> { DuckDns("a.b", "t") }
    }
}
