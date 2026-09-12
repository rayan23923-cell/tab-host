package com.tabhost.server.identity.auth

import com.tabhost.server.core.config.AppConfig
import com.tabhost.server.core.error.AppException
import com.tabhost.server.core.id.Ids
import com.tabhost.server.identity.device.Device
import com.tabhost.server.identity.device.DeviceRepository
import com.tabhost.server.identity.device.DeviceType
import com.tabhost.server.identity.rbac.RbacRepository
import com.tabhost.server.identity.user.UserRepository
import java.time.Instant
import java.time.temporal.ChronoUnit

data class LoginResult(
    val accessToken: String,
    val accessTokenExpiresAt: String,
    val refreshToken: String,
    val refreshTokenExpiresAt: String,
    val userId: String,
    val username: String,
    val fullName: String,
    val roles: List<String>,
)

data class DeviceRegistration(
    val deviceType: DeviceType,
    val deviceName: String,
    val appVersion: String,
    val osVersion: String,
)

/**
 * Login / refresh / logout use cases. Framework-agnostic on purpose: the `:api` module
 * translates HTTP requests into these calls and [AppException]s into HTTP responses —
 * this class knows nothing about Ktor.
 */
class AuthService(
    private val users: UserRepository,
    private val rbac: RbacRepository,
    private val devices: DeviceRepository,
    private val refreshTokens: RefreshTokenRepository,
    private val jwtService: JwtService,
    private val config: AppConfig,
) {
    suspend fun login(username: String, password: String, device: DeviceRegistration): LoginResult {
        val user = users.findByUsername(username)
            ?: throw invalidCredentials()

        if (!PasswordHasher.verify(password, user.passwordHash)) {
            throw invalidCredentials()
        }
        if (!user.isActive) {
            throw accountDisabled()
        }

        val now = Instant.now()
        val deviceRow = Device(
            id = Ids.newId(),
            userId = user.id,
            deviceType = device.deviceType,
            deviceName = device.deviceName,
            appVersion = device.appVersion,
            osVersion = device.osVersion,
            lastSeenAt = now.toString(),
            createdAt = now.toString(),
        )
        devices.insert(deviceRow)

        val roles = rbac.listRolesForUser(user.id).map { it.name }
        return issueTokens(user.id, user.username, user.fullName, roles, deviceRow.id, now)
    }

    suspend fun refresh(rawRefreshToken: String): LoginResult {
        val existing = refreshTokens.findByHash(RefreshTokenCrypto.hash(rawRefreshToken))
            ?: throw invalidRefreshToken()

        val now = Instant.now()
        if (existing.revokedAt != null || Instant.parse(existing.expiresAt).isBefore(now)) {
            throw invalidRefreshToken()
        }

        val user = users.findById(existing.userId) ?: throw invalidRefreshToken()
        if (!user.isActive) {
            throw accountDisabled()
        }

        // Rotation: the presented refresh token is single-use, whether or not the caller
        // ever redeems the new one — this limits replay of a stolen (but unused) token.
        refreshTokens.revoke(existing.id, now.toString())

        val roles = rbac.listRolesForUser(user.id).map { it.name }
        return issueTokens(user.id, user.username, user.fullName, roles, existing.deviceId, now)
    }

    suspend fun logout(rawRefreshToken: String) {
        val existing = refreshTokens.findByHash(RefreshTokenCrypto.hash(rawRefreshToken)) ?: return
        refreshTokens.revoke(existing.id, Instant.now().toString())
    }

    private suspend fun issueTokens(
        userId: String,
        username: String,
        fullName: String,
        roles: List<String>,
        deviceId: String,
        now: Instant,
    ): LoginResult {
        val accessToken = jwtService.createAccessToken(userId, username, config.tokenExpirationMinutes)
        val accessTokenExpiresAt = now.plus(config.tokenExpirationMinutes, ChronoUnit.MINUTES)

        val rawRefreshToken = RefreshTokenCrypto.generateRawToken()
        val refreshTokenExpiresAt = now.plus(REFRESH_TOKEN_VALIDITY_DAYS, ChronoUnit.DAYS)
        refreshTokens.insert(
            RefreshToken(
                id = Ids.newId(),
                userId = userId,
                deviceId = deviceId,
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
            userId = userId,
            username = username,
            fullName = fullName,
            roles = roles,
        )
    }

    private fun invalidCredentials() =
        AppException.Unauthorized(code = "INVALID_CREDENTIALS", message = "Invalid username or password")

    private fun invalidRefreshToken() =
        AppException.Unauthorized(code = "INVALID_REFRESH_TOKEN", message = "Refresh token is invalid or expired")

    private fun accountDisabled() =
        AppException.Unauthorized(code = "ACCOUNT_DISABLED", message = "This account has been disabled")

    companion object {
        private const val REFRESH_TOKEN_VALIDITY_DAYS = 30L
    }
}
