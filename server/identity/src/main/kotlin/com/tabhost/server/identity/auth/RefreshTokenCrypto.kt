package com.tabhost.server.identity.auth

import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64

/**
 * Refresh tokens are opaque random strings, not JWTs: only their SHA-256 hash is ever
 * persisted (same principle as password hashing), so a database leak alone can't be
 * replayed as a live refresh token.
 */
object RefreshTokenCrypto {
    private val random = SecureRandom()

    fun generateRawToken(): String {
        val bytes = ByteArray(48)
        random.nextBytes(bytes)
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)
    }

    fun hash(rawToken: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(rawToken.toByteArray(Charsets.UTF_8))
        return digest.joinToString(separator = "") { "%02x".format(it) }
    }
}
