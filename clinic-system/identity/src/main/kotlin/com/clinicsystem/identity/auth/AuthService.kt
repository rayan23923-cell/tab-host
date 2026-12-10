package com.clinicsystem.identity.auth

import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.identity.user.UserRole
import java.time.Instant
import java.time.temporal.ChronoUnit

data class LoginResult(
    val accessToken: String,
    val accessTokenExpiresAt: String,
    val refreshToken: String,
    val refreshTokenExpiresAt: String,
    val userId: String,
    val clinicId: String,
    val username: String,
    val email: String,
    val defaultRole: UserRole,
    val permissions: List<String>,
    val isSuperAdmin: Boolean,
    val profileImage: String?,
)

/**
 * Login / refresh / logout use cases. Framework-agnostic on purpose: the `:api` module
 * translates HTTP requests into these calls and [AppException]s into HTTP responses — this
 * class knows nothing about Ktor.
 *
 * Login is by email + password, not username + password: the client's own model already treats
 * `ClinicUser.email` as the identity it authenticates with (it was the Firebase Auth identity
 * before this backend replaced Firebase), and email is unique across the whole platform, which
 * sidesteps needing a clinicId just to disambiguate who is logging in.
 */
class AuthService(
    private val clinicUsers: ClinicUserRepository,
    private val refreshTokens: RefreshTokenRepository,
    private val jwtService: JwtService,
    private val config: AppConfig,
) {
    suspend fun login(email: String, password: String): LoginResult {
        val identifier = email.trim()
        // Staff accounts added from the app often have only a username (e.g. a pharmacist named
        // "pharmacy"), so the login field also accepts a username when it is unique.
        val user = clinicUsers.findByEmail(identifier)
            ?: clinicUsers.findByUsername(identifier).filter { it.isActive }.singleOrNull()
            ?: throw invalidCredentials()

        if (!PasswordHasher.verify(password, user.passwordHash)) {
            throw invalidCredentials()
        }
        if (!user.isActive) {
            throw accountDisabled()
        }

        return issueTokens(user, Instant.now())
    }

    suspend fun refresh(rawRefreshToken: String): LoginResult {
        val existing = refreshTokens.findByHash(RefreshTokenCrypto.hash(rawRefreshToken))
            ?: throw invalidRefreshToken()

        val now = Instant.now()
        if (existing.revokedAt != null || Instant.parse(existing.expiresAt).isBefore(now)) {
            throw invalidRefreshToken()
        }

        val user = clinicUsers.findById(existing.clinicUserId) ?: throw invalidRefreshToken()
        if (!user.isActive) {
            throw accountDisabled()
        }

        // Rotation: the presented refresh token is single-use, whether or not the caller ever
        // redeems the new one — this limits replay of a stolen (but unused) token.
        refreshTokens.revoke(existing.id, now.toString())

        return issueTokens(user, now)
    }

    suspend fun logout(rawRefreshToken: String) {
        val existing = refreshTokens.findByHash(RefreshTokenCrypto.hash(rawRefreshToken)) ?: return
        refreshTokens.revoke(existing.id, Instant.now().toString())
    }

    /**
     * Self-service password change: requires knowing the current password (a caller with only a
     * still-valid access token but no password, e.g. a stolen session, can't use this to lock the
     * real owner out). Does not touch existing refresh tokens — unlike a full "revoke everywhere"
     * flow, this only defends against a leaked/guessed password, so leaving other already-trusted
     * devices logged in is an acceptable tradeoff.
     */
    suspend fun changePassword(userId: String, currentPassword: String, newPassword: String) {
        val user = clinicUsers.findById(userId) ?: throw invalidCredentials()
        if (!PasswordHasher.verify(currentPassword, user.passwordHash)) {
            throw AppException.Unauthorized(code = "INVALID_CREDENTIALS", message = "Current password is incorrect")
        }
        if (newPassword.length < MIN_PASSWORD_LENGTH) {
            throw AppException.Validation(
                code = "PASSWORD_TOO_SHORT",
                message = "New password must be at least $MIN_PASSWORD_LENGTH characters",
            )
        }
        clinicUsers.update(
            user.copy(passwordHash = PasswordHasher.hash(newPassword), updatedAt = Instant.now().toString()),
        )
    }

    private suspend fun issueTokens(user: ClinicUser, now: Instant): LoginResult {
        val accessToken = jwtService.createAccessToken(
            userId = user.id,
            clinicId = user.clinicId,
            isSuperAdmin = user.isSuperAdmin,
            expiresInMinutes = config.tokenExpirationMinutes,
        )
        val accessTokenExpiresAt = now.plus(config.tokenExpirationMinutes, ChronoUnit.MINUTES)

        val rawRefreshToken = RefreshTokenCrypto.generateRawToken()
        val refreshTokenExpiresAt = now.plus(config.refreshTokenValidityDays, ChronoUnit.DAYS)
        refreshTokens.insert(
            RefreshToken(
                id = Ids.newId(),
                clinicUserId = user.id,
                tokenHash = RefreshTokenCrypto.hash(rawRefreshToken),
                issuedAt = now.toString(),
                expiresAt = refreshTokenExpiresAt.toString(),
                revokedAt = null,
            ),
        )

        return LoginResult(
            accessToken = accessToken,
            accessTokenExpiresAt = accessTokenExpiresAt.toString(),
            refreshToken = rawRefreshToken,
            refreshTokenExpiresAt = refreshTokenExpiresAt.toString(),
            userId = user.id,
            clinicId = user.clinicId,
            username = user.username,
            email = user.email,
            defaultRole = user.defaultRole,
            permissions = user.permissions,
            isSuperAdmin = user.isSuperAdmin,
            profileImage = user.profileImage,
        )
    }

    private fun invalidCredentials() =
        AppException.Unauthorized(code = "INVALID_CREDENTIALS", message = "Invalid email or password")

    private fun invalidRefreshToken() =
        AppException.Unauthorized(code = "INVALID_REFRESH_TOKEN", message = "Refresh token is invalid or expired")

    private fun accountDisabled() =
        AppException.Unauthorized(code = "ACCOUNT_DISABLED", message = "This account has been disabled")

    companion object {
        const val MIN_PASSWORD_LENGTH = 8
    }
}
