package com.clinicsystem.api.license

import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.database.DataSourceFactory
import java.io.File
import java.nio.file.Files
import java.security.KeyPairGenerator
import java.security.Signature
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class LicenseManagerTest {
    private val day = 24L * 60 * 60 * 1000
    private val start = 1_800_000_000_000L
    private var now = start
    private val dir: File = Files.createTempDirectory("license-test").toFile().also { it.deleteOnExit() }
    private val portal = FakeLicensePortal()
    private val machine = MachineId.fromFingerprint("test-device")

    private fun manager(file: File = File(dir, "clinic-license.json"), db: javax.sql.DataSource? = null) =
        LicenseManager(file, db, machine, portal, clock = { now }, machineName = "test")

    @Test
    fun `ed25519 matches the JDK and the RFC 8032 vector`() {
        val rfcKey = hex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
        val rfcSig = hex(
            "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b",
        )
        assertTrue(Ed25519.verify(rfcKey, ByteArray(0), rfcSig))
        assertFalse(Ed25519.verify(rfcKey, byteArrayOf(1), rfcSig))

        repeat(20) { i ->
            val keys = KeyPairGenerator.getInstance("Ed25519").generateKeyPair()
            val pub = keys.public.encoded.takeLast(32).toByteArray()
            val message = "رسالة $i".toByteArray()
            val sig = Signature.getInstance("Ed25519").run { initSign(keys.private); update(message); sign() }
            assertTrue(Ed25519.verify(pub, message, sig))
            sig[i % 64] = (sig[i % 64].toInt() xor 1).toByte()
            assertFalse(Ed25519.verify(pub, message, sig))
        }
    }

    @Test
    fun `machine id has the portal's shape`() {
        assertTrue(Regex("^[A-F0-9]{4}(-[A-F0-9]{4}){3}$").matches(machine))
        assertEquals(machine, MachineId.fromFingerprint(" TEST-device "))
    }

    @Test
    fun `the trial runs 28 days and then the server is read-only`() {
        val license = manager()
        assertEquals(LicenseState.TRIAL, license.state())
        assertEquals(28, license.status().trialDaysLeft)
        now += 27 * day + 1
        assertEquals(LicenseState.TRIAL, license.state())
        assertEquals(1, license.status().trialDaysLeft)
        now += day
        assertEquals(LicenseState.EXPIRED, license.state())
        assertEquals(0, license.status().trialDaysLeft)
        // No network before activation.
        assertEquals(LicenseState.EXPIRED, license.checkIn())
        assertEquals(0, portal.checks)
    }

    @Test
    fun `a trial that ended at 14 days opens again for the 14 added days`() {
        val file = File(dir, "clinic-license.json")
        fun old() = LicenseManager(file, null, machine, portal, clock = { now }, machineName = "test", trialDays = 14)
        old()
        now += 18 * day
        assertEquals(LicenseState.EXPIRED, old().state())
        val updated = manager(file)
        assertEquals(LicenseState.TRIAL, updated.state())
        assertEquals(10, updated.status().trialDaysLeft)
    }

    @Test
    fun `turning the clock back does not lengthen the trial`() {
        val license = manager()
        now += 29 * day
        assertEquals(LicenseState.EXPIRED, license.state())
        now = start
        assertEquals(LicenseState.EXPIRED, license.state())
        assertEquals(LicenseState.EXPIRED, manager().state())
    }

    @Test
    fun `deleting the licence file does not restart the trial`() {
        val dbFile = File(dir, "clinic.db")
        val config = AppConfig.load(env = { key -> if (key == "DATABASE_PATH") dbFile.absolutePath else null })
        val db = DataSourceFactory.create(config)
        val file = File(dir, "clinic-license.json")
        manager(file, db)
        now += 34 * day
        file.delete()
        assertEquals(LicenseState.EXPIRED, manager(file, db).state())
    }

    @Test
    fun `activation binds the code to this machine and survives a restart`() {
        val license = manager()
        now += 30 * day
        val status = license.activate(" aaaa bbbb cccc dddd ")
        assertEquals("ACTIVE", status.state)
        assertEquals("عيادة النور", status.licensedTo)
        assertEquals("AAAA-••••-••••-DDDD", status.code)
        assertNull(status.trialEndsAt)
        assertEquals(LicenseState.ACTIVE, manager().state())
    }

    @Test
    fun `refused, malformed and unreachable activations say why`() {
        val license = manager()
        assertEquals("LICENSE_CODE_INVALID", assertFailsWith<LicenseActivationException> { license.activate("123") }.code)
        assertEquals(0, portal.activations)
        val refused = assertFailsWith<LicenseActivationException> { license.activate("ZZZZ-ZZZZ-ZZZZ-ZZZZ") }
        assertEquals("رمز التفعيل غير صحيح.", refused.message)
        portal.reachable = false
        assertTrue(assertFailsWith<LicenseActivationException> { license.activate("AAAA-BBBB-CCCC-DDDD") }.unreachable)
        assertEquals(LicenseState.TRIAL, license.state())
    }

    @Test
    fun `a licence for another machine or product is not accepted`() {
        val license = manager()
        portal.machineOverride = "0000-0000-0000-0000"
        assertEquals("LICENSE_INVALID", assertFailsWith<LicenseActivationException> { license.activate("AAAA-BBBB-CCCC-DDDD") }.code)
        portal.machineOverride = null
        portal.product = "dental"
        assertEquals("LICENSE_INVALID", assertFailsWith<LicenseActivationException> { license.activate("AAAA-BBBB-CCCC-DDDD") }.code)
        assertEquals(LicenseState.TRIAL, license.state())
    }

    @Test
    fun `a licence signed by another key is refused once one is pinned`() {
        val file = File(dir, "clinic-license.json")
        manager(file).activate("AAAA-BBBB-CCCC-DDDD")
        val other = FakeLicensePortal()
        val license = LicenseManager(file, null, machine, other, clock = { now }, machineName = "test")
        assertEquals("LICENSE_INVALID", assertFailsWith<LicenseActivationException> { license.activate("AAAA-BBBB-CCCC-DDDD") }.code)
        assertEquals(LicenseState.ACTIVE, license.state())
    }

    @Test
    fun `the portal stops and starts the server`() {
        val license = manager()
        license.activate("AAAA-BBBB-CCCC-DDDD")
        assertEquals(LicenseManager.ACTIVE_CHECK_MS, license.nextCheckDelayMs())

        portal.stopped = true
        assertEquals(LicenseState.STOPPED, license.checkIn())
        assertEquals(LicenseManager.STOPPED_CHECK_MS, license.nextCheckDelayMs())
        assertEquals(LicenseState.STOPPED, manager().state())

        // No internet: the last answer stands.
        portal.reachable = false
        assertEquals(LicenseState.STOPPED, license.checkIn())

        portal.reachable = true
        portal.stopped = false
        assertEquals(LicenseState.ACTIVE, license.checkIn())
        assertNotNull(license.status().lastCheckAt)

        // Without internet an active server keeps working.
        portal.reachable = false
        assertEquals(LicenseState.ACTIVE, license.checkIn())
    }

    private fun hex(s: String) = s.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
}
