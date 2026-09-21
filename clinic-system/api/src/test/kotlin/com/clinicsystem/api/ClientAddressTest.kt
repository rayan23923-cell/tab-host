package com.clinicsystem.api

import com.clinicsystem.api.plugins.isIpAddressLiteral
import com.clinicsystem.api.plugins.isLoopbackAddress
import com.clinicsystem.api.plugins.resolveClientAddress
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class ClientAddressTest {
    @Test
    fun `through the tunnel the real caller comes from X-Forwarded-For`() {
        assertEquals("203.0.113.9", resolveClientAddress(peer = "127.0.0.1", forwardedFor = "203.0.113.9"))
        assertEquals("203.0.113.9", resolveClientAddress(peer = "localhost", forwardedFor = "203.0.113.9"))
        assertEquals("203.0.113.9", resolveClientAddress(peer = "0:0:0:0:0:0:0:1", forwardedFor = "203.0.113.9"))
    }

    @Test
    fun `only the first address of a forwarded chain counts`() {
        assertEquals("203.0.113.9", resolveClientAddress(peer = "127.0.0.1", forwardedFor = "203.0.113.9, 10.0.0.1"))
    }

    @Test
    fun `an IPv6 caller is accepted`() {
        assertEquals("2001:db8::1", resolveClientAddress(peer = "127.0.0.1", forwardedFor = "2001:db8::1"))
    }

    @Test
    fun `a caller on the LAN, the tailnet or the internet cannot spoof the header`() {
        assertEquals("192.168.1.50", resolveClientAddress(peer = "192.168.1.50", forwardedFor = "1.2.3.4"))
        assertEquals("100.64.0.1", resolveClientAddress(peer = "100.64.0.1", forwardedFor = "1.2.3.4"))
        assertEquals("203.0.113.9", resolveClientAddress(peer = "203.0.113.9", forwardedFor = "1.2.3.4"))
    }

    @Test
    fun `without the header, or with junk in it, the peer address is used`() {
        assertEquals("127.0.0.1", resolveClientAddress(peer = "127.0.0.1", forwardedFor = null))
        assertEquals("127.0.0.1", resolveClientAddress(peer = "127.0.0.1", forwardedFor = ""))
        assertEquals("127.0.0.1", resolveClientAddress(peer = "127.0.0.1", forwardedFor = "<script>alert(1)</script>"))
        assertEquals("127.0.0.1", resolveClientAddress(peer = "127.0.0.1", forwardedFor = "999.1.1.1"))
    }

    @Test
    fun `loopback detection`() {
        assertTrue(isLoopbackAddress("127.0.0.1"))
        assertTrue(isLoopbackAddress("127.5.6.7"))
        assertTrue(isLoopbackAddress("localhost"))
        assertTrue(isLoopbackAddress("::1"))
        assertFalse(isLoopbackAddress("192.168.1.1"))
        assertFalse(isLoopbackAddress("100.64.0.2"))
        assertFalse(isLoopbackAddress("1.127.0.1"))
    }

    @Test
    fun `address literals are validated`() {
        assertTrue(isIpAddressLiteral("8.8.8.8"))
        assertTrue(isIpAddressLiteral("fd7a:115c:a1e0::1"))
        assertFalse(isIpAddressLiteral("8.8.8"))
        assertFalse(isIpAddressLiteral("8.8.8.256"))
        assertFalse(isIpAddressLiteral("evil.example.com"))
        assertFalse(isIpAddressLiteral(""))
    }
}
