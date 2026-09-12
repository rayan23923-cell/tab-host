package com.tabhost.server.identity.auth

import com.auth0.jwt.JWT
import com.auth0.jwt.algorithms.Algorithm
import com.auth0.jwt.exceptions.JWTVerificationException
import com.auth0.jwt.interfaces.DecodedJWT
import java.time.Instant
import java.time.temporal.ChronoUnit

/**
 * Identity carried by a verified access token — deliberately just enough to look the
 * user's *current* roles/permissions up again. Permissions are never embedded in the
 * token itself: a revoked permission must take effect immediately, not after the access
 * token (which lives for [com.tabhost.server.core.config.AppConfig.tokenExpirationMinutes])
 * expires.
 */
data class AuthenticatedPrincipal(val userId: String, val username: String)

private const val ISSUER = "tabhost-server"
private const val CLAIM_USERNAME = "username"

/** Issues and verifies self-signed HS256 JWTs. No external identity provider involved. */
class JwtService(private val secret: String) {
    private val algorithm = Algorithm.HMAC256(secret)

    fun createAccessToken(userId: String, username: String, expiresInMinutes: Long): String {
        val now = Instant.now()
        return JWT.create()
            .withIssuer(ISSUER)
            .withSubject(userId)
            .withClaim(CLAIM_USERNAME, username)
            .withIssuedAt(now)
            .withExpiresAt(now.plus(expiresInMinutes, ChronoUnit.MINUTES))
            .sign(algorithm)
    }

    fun verifyAccessToken(token: String): AuthenticatedPrincipal? = try {
        val decoded: DecodedJWT = JWT.require(algorithm).withIssuer(ISSUER).build().verify(token)
        AuthenticatedPrincipal(userId = decoded.subject, username = decoded.getClaim(CLAIM_USERNAME).asString())
    } catch (_: JWTVerificationException) {
        null
    }
}
