package com.tabhost.server.identity.auth

import com.tabhost.server.core.config.AppConfig
import com.tabhost.server.core.error.AppException
import com.tabhost.server.identity.IdentityTestSupport
import com.tabhost.server.identity.device.DeviceType
import com.tabhost.server.identity.device.ExposedDeviceRepository
import com.tabhost.server.identity.rbac.ExposedRbacRepository
import com.tabhost.server.identity.user.ExposedUserRepository
import java.time.Instant
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

class AuthServiceTest {

    private val device = DeviceRegistration(DeviceType.TABLET, "Honor Pad X9", "1.0.0", "Android 13")

    @Test
    fun `login with correct credentials returns tokens and roles`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val users = ExposedUserRepository(db)
        val rbac = ExposedRbacRepository(db)
        val devices = ExposedDeviceRepository(db)
        val refreshTokens = ExposedRefreshTokenRepository(db)
        val config = AppConfig.load(env = { null })
        val service = AuthService(users, rbac, devices, refreshTokens, JwtService(config.jwtSecret), config)

        AdminBootstrap.ensureAdminExists(users, rbac, "admin-password")

        val result = service.login("admin", "admin-password", device)

        assertEquals("admin", result.username)
        assertEquals(listOf("ADMIN"), result.roles)
        assertTrue(result.accessToken.isNotBlank())
        assertTrue(result.refreshToken.isNotBlank())
    }

    @Test
    fun `login with wrong password is rejected`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val users = ExposedUserRepository(db)
        val rbac = ExposedRbacRepository(db)
        val devices = ExposedDeviceRepository(db)
        val refreshTokens = ExposedRefreshTokenRepository(db)
        val config = AppConfig.load(env = { null })
        val service = AuthService(users, rbac, devices, refreshTokens, JwtService(config.jwtSecret), config)

        AdminBootstrap.ensureAdminExists(users, rbac, "admin-password")

        val error = assertFailsWith<AppException.Unauthorized> {
            service.login("admin", "wrong-password", device)
        }
        assertEquals("INVALID_CREDENTIALS", error.code)
    }

    @Test
    fun `refresh rotates the token and old one can no longer be used`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val users = ExposedUserRepository(db)
        val rbac = ExposedRbacRepository(db)
        val devices = ExposedDeviceRepository(db)
        val refreshTokens = ExposedRefreshTokenRepository(db)
        val config = AppConfig.load(env = { null })
        val service = AuthService(users, rbac, devices, refreshTokens, JwtService(config.jwtSecret), config)

        AdminBootstrap.ensureAdminExists(users, rbac, "admin-password")
        val loginResult = service.login("admin", "admin-password", device)

        val refreshed = service.refresh(loginResult.refreshToken)
        // The access token can legitimately be byte-identical to the previous one when both
        // are minted within the same second (JWT timestamps are second-granularity) — that's
        // not a security property to assert on. The refresh token, being random, always differs.
        assertNotEquals(loginResult.refreshToken, refreshed.refreshToken)

        assertFailsWith<AppException.Unauthorized> {
            service.refresh(loginResult.refreshToken)
        }
    }

    @Test
    fun `an expired refresh token is rejected`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val users = ExposedUserRepository(db)
        val rbac = ExposedRbacRepository(db)
        val devices = ExposedDeviceRepository(db)
        val refreshTokens = ExposedRefreshTokenRepository(db)
        val config = AppConfig.load(env = { null })
        val service = AuthService(users, rbac, devices, refreshTokens, JwtService(config.jwtSecret), config)

        AdminBootstrap.ensureAdminExists(users, rbac, "admin-password")
        val admin = users.findByUsername("admin")!!
        devices.insert(
            com.tabhost.server.identity.device.Device(
                id = "dev1",
                userId = admin.id,
                deviceType = DeviceType.TABLET,
                deviceName = "d",
                appVersion = "1",
                osVersion = "1",
                lastSeenAt = "now",
                createdAt = "now",
            ),
        )
        val rawToken = RefreshTokenCrypto.generateRawToken()
        refreshTokens.insert(
            RefreshToken(
                id = "rt1",
                userId = admin.id,
                deviceId = "dev1",
                tokenHash = RefreshTokenCrypto.hash(rawToken),
                issuedAt = Instant.now().minusSeconds(60).toString(),
                expiresAt = Instant.now().minusSeconds(30).toString(),
                revokedAt = null,
            ),
        )

        val error = assertFailsWith<AppException.Unauthorized> { service.refresh(rawToken) }
        assertEquals("INVALID_REFRESH_TOKEN", error.code)
    }

    @Test
    fun `logout revokes the refresh token`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val users = ExposedUserRepository(db)
        val rbac = ExposedRbacRepository(db)
        val devices = ExposedDeviceRepository(db)
        val refreshTokens = ExposedRefreshTokenRepository(db)
        val config = AppConfig.load(env = { null })
        val service = AuthService(users, rbac, devices, refreshTokens, JwtService(config.jwtSecret), config)

        AdminBootstrap.ensureAdminExists(users, rbac, "admin-password")
        val loginResult = service.login("admin", "admin-password", device)

        service.logout(loginResult.refreshToken)

        assertFailsWith<AppException.Unauthorized> {
            service.refresh(loginResult.refreshToken)
        }
    }
}
