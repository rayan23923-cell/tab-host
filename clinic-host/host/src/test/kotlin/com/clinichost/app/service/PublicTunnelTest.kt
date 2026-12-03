package com.clinichost.app.service

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertIs
import kotlin.test.assertTrue
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest

@OptIn(ExperimentalCoroutinesApi::class)
class PublicTunnelTest {

    private val config = TunnelConfig(
        host = "203.0.113.5",
        user = "tunnel",
        privateKeyPem = "-----BEGIN EC PRIVATE KEY-----\nabc\n-----END EC PRIVATE KEY-----",
        hostKeyLine = "203.0.113.5 ecdsa-sha2-nistp256 AAAA",
        localPort = 8080,
    )

    private class FakeSession(var alive: Boolean = true) : TunnelSession {
        var closed = false
        override val isAlive get() = alive
        override fun close() {
            closed = true
            alive = false
        }
    }

    private class ScriptedConnector(private val steps: MutableList<() -> TunnelSession>) : TunnelConnector {
        var attempts = 0
        override fun connect(config: TunnelConfig): TunnelSession {
            attempts++
            return (if (steps.size > 1) steps.removeAt(0) else steps[0]).invoke()
        }
    }

    private fun TestScope.tunnel(connector: TunnelConnector) =
        PublicTunnel(this, connector, ioDispatcher = StandardTestDispatcher(testScheduler), aliveCheckMs = 1_000)

    @Test
    fun `connects and reports the connection`() = runTest {
        val session = FakeSession()
        val t = tunnel(ScriptedConnector(mutableListOf({ session })))
        t.start(config)
        runCurrent()
        assertIs<TunnelStatus.Connected>(t.status.value)
        t.stop()
        runCurrent()
        assertEquals(TunnelStatus.Off, t.status.value)
        assertTrue(session.closed, "stopping must close the connection")
    }

    @Test
    fun `without internet it waits with a growing delay and keeps the reason`() = runTest {
        val connector = ScriptedConnector(mutableListOf({ throw java.net.UnknownHostException("no internet") }))
        val t = tunnel(connector)
        t.start(config)
        runCurrent()
        val first = assertIs<TunnelStatus.Waiting>(t.status.value)
        assertEquals("no internet", first.reason)
        assertEquals(5, first.retryInSeconds)

        advanceTimeBy(5_001)
        runCurrent()
        assertEquals(2, connector.attempts)
        assertEquals(10, assertIs<TunnelStatus.Waiting>(t.status.value).retryInSeconds)

        // 5, 10, 20, 40 then it stays at 60 seconds.
        repeat(6) {
            advanceTimeBy(61_000)
            runCurrent()
        }
        assertEquals(60, assertIs<TunnelStatus.Waiting>(t.status.value).retryInSeconds)
        t.stop()
    }

    @Test
    fun `reconnects by itself after the connection drops and then the internet returns`() = runTest {
        val first = FakeSession()
        val second = FakeSession()
        val connector = ScriptedConnector(
            mutableListOf(
                { first },
                { throw java.io.IOException("network is unreachable") },
                { second },
            ),
        )
        val t = tunnel(connector)
        t.start(config)
        runCurrent()
        assertIs<TunnelStatus.Connected>(t.status.value)

        first.alive = false // Wi-Fi dropped
        advanceTimeBy(1_500)
        runCurrent()
        assertIs<TunnelStatus.Waiting>(t.status.value)
        assertTrue(first.closed)

        advanceTimeBy(5_001) // retry #1 fails: still no internet
        runCurrent()
        assertEquals("network is unreachable", assertIs<TunnelStatus.Waiting>(t.status.value).reason)

        advanceTimeBy(10_001) // retry #2 succeeds
        runCurrent()
        assertIs<TunnelStatus.Connected>(t.status.value)
        assertEquals(3, connector.attempts)
        t.stop()
    }

    @Test
    fun `retryNow skips the waiting time`() = runTest {
        val connector = ScriptedConnector(mutableListOf({ throw java.io.IOException("down") }, { FakeSession() }))
        val t = tunnel(connector)
        t.start(config)
        runCurrent()
        assertIs<TunnelStatus.Waiting>(t.status.value)
        t.retryNow()
        runCurrent()
        assertIs<TunnelStatus.Connected>(t.status.value)
        t.stop()
    }

    @Test
    fun `starting twice does not open two connections`() = runTest {
        val connector = ScriptedConnector(mutableListOf({ FakeSession() }))
        val t = tunnel(connector)
        t.start(config)
        t.start(config)
        runCurrent()
        assertEquals(1, connector.attempts)
        t.stop()
    }

    @Test
    fun `a setup file is validated before it is trusted`() {
        val good = """{"host":"203.0.113.5","user":"tunnel","privateKey":"-----BEGIN EC PRIVATE KEY-----\nabc","hostKey":"203.0.113.5 ecdsa-sha2-nistp256 AAAA","publicUrl":"https://example.org:8443"}"""
        val (cfg, url) = TunnelImport.parse(good)
        assertEquals("203.0.113.5", cfg.host)
        assertEquals(22, cfg.port)
        assertEquals(TunnelConfig.DEFAULT_REMOTE_PORT, cfg.remotePort)
        assertEquals("https://example.org:8443", url)

        assertFailsWith<IllegalStateException> { TunnelImport.parse("""{"host":"h","user":"u","hostKey":"h ecdsa-sha2-nistp256 A"}""") }
        assertFailsWith<IllegalArgumentException> { TunnelImport.parse("""{"host":"h","user":"u","privateKey":"not a key","hostKey":"h ecdsa-sha2-nistp256 A"}""") }
        assertFailsWith<IllegalArgumentException> { TunnelImport.parse("""{"host":"h","user":"u","privateKey":"-----BEGIN EC PRIVATE KEY-----","hostKey":"just-one-word"}""") }
    }
}
