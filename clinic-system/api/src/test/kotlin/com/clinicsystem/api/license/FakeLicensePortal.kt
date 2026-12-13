package com.clinicsystem.api.license

import java.io.IOException
import java.security.KeyPairGenerator
import java.security.Signature
import java.util.Base64

/**
 * Stands in for the licensing portal on the hosting: signs licences with its own Ed25519 key exactly as the portal
 * does (`sodium_crypto_sign_detached` over the JSON payload), and answers check-ins as told.
 */
class FakeLicensePortal(
    var codes: Map<String, String> = mapOf("AAAA-BBBB-CCCC-DDDD" to "عيادة النور"),
) : LicensePortal {
    private val keys = KeyPairGenerator.getInstance("Ed25519").generateKeyPair()
    val publicKey: String = Base64.getEncoder().encodeToString(keys.public.encoded.takeLast(32).toByteArray())

    var reachable = true
    var stopped = false
    var product = LicenseManager.PRODUCT
    var machineOverride: String? = null
    var activations = 0
    var checks = 0

    fun sign(payload: String): String {
        val signer = Signature.getInstance("Ed25519")
        signer.initSign(keys.private)
        signer.update(payload.toByteArray(Charsets.UTF_8))
        return Base64.getEncoder().encodeToString(signer.sign())
    }

    override fun activate(code: String, machineId: String, machineName: String): ActivationResult {
        if (!reachable) throw IOException("offline")
        activations++
        val university = codes[code] ?: return ActivationResult.Refused("رمز التفعيل غير صحيح.")
        val payload = """{"code":"$code","product":"$product","university":"$university","machine_id":"${machineOverride ?: machineId}","activated_at":"2026-12-12T18:00:00+00:00"}"""
        return ActivationResult.Activated(SignedLicense(payload, sign(payload), publicKey))
    }

    override fun check(code: String, machineId: String): CheckResult {
        checks++
        return when {
            !reachable -> CheckResult.UNREACHABLE
            stopped -> CheckResult.STOPPED
            else -> CheckResult.ACTIVE
        }
    }
}
