package com.clinicsystem.identity.auth

import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.IdentityTestSupport
import com.clinicsystem.identity.clinic.ExposedClinicRepository
import com.clinicsystem.identity.user.ExposedClinicUserRepository
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class AuthServiceTest {

    private fun newService(): Triple<AuthService, ExposedClinicRepository, ExposedClinicUserRepository> {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val clinics = ExposedClinicRepository(db)
        val clinicUsers = ExposedClinicUserRepository(db)
        val refreshTokens = ExposedRefreshTokenRepository(db)
        val config = AppConfig.load(env = { null })
        val service = AuthService(clinicUsers, refreshTokens, JwtService(config.jwtSecret), config)
        return Triple(service, clinics, clinicUsers)
    }

    @Test
    fun `login with correct credentials returns tokens and the user's permissions`() = runTest {
        val (service, clinics, clinicUsers) = newService()
        AdminBootstrap.ensureAdminExists(clinics, clinicUsers, "admin@clinic.local", "admin-password")

        val result = service.login("admin@clinic.local", "admin-password")

        assertEquals("admin", result.username)
        assertEquals(AdminBootstrap.DEFAULT_CLINIC_ID, result.clinicId)
        assertTrue(result.isSuperAdmin)
        assertTrue(result.accessToken.isNotBlank())
        assertTrue(result.refreshToken.isNotBlank())
    }

    @Test
    fun `login with wrong password is rejected`() = runTest {
        val (service, clinics, clinicUsers) = newService()
        AdminBootstrap.ensureAdminExists(clinics, clinicUsers, "admin@clinic.local", "admin-password")

        val error = assertFailsWith<AppException.Unauthorized> {
            service.login("admin@clinic.local", "wrong-password")
        }
        assertEquals("INVALID_CREDENTIALS", error.code)
    }

    @Test
    fun `login with an unknown email is rejected`() = runTest {
        val (service, _, _) = newService()

        val error = assertFailsWith<AppException.Unauthorized> {
            service.login("nobody@clinic.local", "whatever")
        }
        assertEquals("INVALID_CREDENTIALS", error.code)
    }

    @Test
    fun `refresh rotates the token and the old one can no longer be used`() = runTest {
        val (service, clinics, clinicUsers) = newService()
        AdminBootstrap.ensureAdminExists(clinics, clinicUsers, "admin@clinic.local", "admin-password")
        val loginResult = service.login("admin@clinic.local", "admin-password")

        val refreshed = service.refresh(loginResult.refreshToken)
        // The access token can legitimately be byte-identical to the previous one when both are
        // minted within the same second (JWT timestamps are second-granularity) — that's not a
        // security property to assert on. The refresh token, being random, always differs.
        assertNotEquals(loginResult.refreshToken, refreshed.refreshToken)

        assertFailsWith<AppException.Unauthorized> {
            service.refresh(loginResult.refreshToken)
        }
    }

    @Test
    fun `an expired refresh token is rejected`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val clinics = ExposedClinicRepository(db)
        val clinicUsers = ExposedClinicUserRepository(db)
        val refreshTokens = ExposedRefreshTokenRepository(db)
        val config = AppConfig.load(env = { null })
        val service = AuthService(clinicUsers, refreshTokens, JwtService(config.jwtSecret), config)

        AdminBootstrap.ensureAdminExists(clinics, clinicUsers, "admin@clinic.local", "admin-password")
        val admin = clinicUsers.findByEmail("admin@clinic.local")!!

        val rawToken = RefreshTokenCrypto.generateRawToken()
        refreshTokens.insert(
            RefreshToken(
                id = "rt1",
                clinicUserId = admin.id,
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
        val (service, clinics, clinicUsers) = newService()
        AdminBootstrap.ensureAdminExists(clinics, clinicUsers, "admin@clinic.local", "admin-password")
        val loginResult = service.login("admin@clinic.local", "admin-password")

        service.logout(loginResult.refreshToken)

        assertFailsWith<AppException.Unauthorized> {
            service.refresh(loginResult.refreshToken)
        }
    }

    @Test
    fun `a disabled account cannot log in`() = runTest {
        val (service, clinics, clinicUsers) = newService()
        AdminBootstrap.ensureAdminExists(clinics, clinicUsers, "admin@clinic.local", "admin-password")
        val admin = clinicUsers.findByEmail("admin@clinic.local")!!
        clinicUsers.update(admin.copy(isActive = false))

        val error = assertFailsWith<AppException.Unauthorized> {
            service.login("admin@clinic.local", "admin-password")
        }
        assertEquals("ACCOUNT_DISABLED", error.code)
    }
}
