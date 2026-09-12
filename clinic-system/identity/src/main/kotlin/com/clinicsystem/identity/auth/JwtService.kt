package com.clinicsystem.identity.auth

import com.auth0.jwt.JWT
import com.auth0.jwt.algorithms.Algorithm
import com.auth0.jwt.exceptions.JWTVerificationException
import com.auth0.jwt.interfaces.DecodedJWT
import java.time.Instant
import java.time.temporal.ChronoUnit

/**
 * Identity carried by a verified access token — deliberately just enough to look the user's
 * *current* row up again. Permissions are never embedded in the token itself: a permission
 * (or the account itself) revoked a second ago must take effect on the very next request, not
 * after the access token expires.
 */
data class AuthenticatedPrincipal(
    val userId: String,
    val clinicId: String,
    val isSuperAdmin: Boolean,
)

private const val ISSUER = "clinic-system-server"
private const val CLAIM_CLINIC_ID = "clinicId"
private const val CLAIM_IS_SUPER_ADMIN = "isSuperAdmin"

/** Issues and verifies self-signed HS256 JWTs. No external identity provider involved. */
class JwtService(private val secret: String) {
    private val algorithm = Algorithm.HMAC256(secret)

    fun createAccessToken(userId: String, clinicId: String, isSuperAdmin: Boolean, expiresInMinutes: Long): String {
        val now = Instant.now()
        return JWT.create()
            .withIssuer(ISSUER)
            .withSubject(userId)
            .withClaim(CLAIM_CLINIC_ID, clinicId)
            .withClaim(CLAIM_IS_SUPER_ADMIN, isSuperAdmin)
            .withIssuedAt(now)
            .withExpiresAt(now.plus(expiresInMinutes, ChronoUnit.MINUTES))
            .sign(algorithm)
    }

    fun verifyAccessToken(token: String): AuthenticatedPrincipal? = try {
        val decoded: DecodedJWT = JWT.require(algorithm).withIssuer(ISSUER).build().verify(token)
        AuthenticatedPrincipal(
            userId = decoded.subject,
            clinicId = decoded.getClaim(CLAIM_CLINIC_ID).asString(),
            isSuperAdmin = decoded.getClaim(CLAIM_IS_SUPER_ADMIN).asBoolean() ?: false,
        )
    } catch (_: JWTVerificationException) {
        null
    }
}
