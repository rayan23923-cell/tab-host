package com.clinichost.app.service

import com.jcraft.jsch.JSch
import java.io.ByteArrayInputStream

/**
 * The real [TunnelConnector]: an SSH client (JSch) that logs in with a key and asks the server to forward its
 * loopback port back to this device (`ssh -R 127.0.0.1:remote:127.0.0.1:local`).
 *
 * Deliberately narrow: only ECDSA P-256 for the host key, the key exchange and the login key (all provided by
 * Android's own crypto, no extra provider needed), the server's host key must match the pinned line exactly,
 * and only public-key login is offered.
 */
class JschTunnelConnector : TunnelConnector {

    override fun connect(config: TunnelConfig): TunnelSession {
        val jsch = JSch()
        jsch.addIdentity("clinic-host-tunnel", config.privateKeyPem.toByteArray(Charsets.UTF_8), null, null)
        jsch.setKnownHosts(ByteArrayInputStream(config.hostKeyLine.toByteArray(Charsets.UTF_8)))

        val session = jsch.getSession(config.user, config.host, config.port)
        session.setConfig("StrictHostKeyChecking", "yes")
        session.setConfig("server_host_key", "ecdsa-sha2-nistp256")
        session.setConfig("PubkeyAcceptedAlgorithms", "ecdsa-sha2-nistp256")
        session.setConfig("kex", "ecdh-sha2-nistp256")
        session.setConfig("PreferredAuthentications", "publickey")
        // Detects a dead connection (Wi-Fi dropped without a clean close) within ~45 s instead of never.
        session.serverAliveInterval = KEEP_ALIVE_MS
        session.serverAliveCountMax = 3

        session.connect(CONNECT_TIMEOUT_MS)
        try {
            session.setPortForwardingR("127.0.0.1", config.remotePort, "127.0.0.1", config.localPort)
        } catch (e: Throwable) {
            session.disconnect()
            throw e
        }
        return object : TunnelSession {
            override val isAlive: Boolean get() = session.isConnected
            override fun close() = session.disconnect()
        }
    }

    private companion object {
        const val CONNECT_TIMEOUT_MS = 15_000
        const val KEEP_ALIVE_MS = 15_000
    }
}
