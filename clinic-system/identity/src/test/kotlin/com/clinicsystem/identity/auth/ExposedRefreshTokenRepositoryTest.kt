package com.clinicsystem.identity.auth

import com.clinicsystem.identity.IdentityTestSupport
import com.clinicsystem.identity.clinic.ExposedClinicRepository
import com.clinicsystem.identity.user.ExposedClinicUserRepository
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlinx.coroutines.test.runTest

class ExposedRefreshTokenRepositoryTest {

    private fun token(id: String, clinicUserId: String, expiresAt: Instant, revokedAt: String? = null) = RefreshToken(
        id = id,
        clinicUserId = clinicUserId,
        tokenHash = "hash-$id",
        issuedAt = Instant.now().minusSeconds(3600).toString(),
        expiresAt = expiresAt.toString(),
        revokedAt = revokedAt,
    )

    @Test
    fun `deleteExpiredAndRevoked removes expired and revoked tokens but keeps live ones`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val clinics = ExposedClinicRepository(db)
        val clinicUsers = ExposedClinicUserRepository(db)
        AdminBootstrap.ensureAdminExists(clinics, clinicUsers, "admin@clinic.local", "admin-password")
        val userId = clinicUsers.findByEmail("admin@clinic.local")!!.id
        val repository = ExposedRefreshTokenRepository(db)
        val now = Instant.now()

        repository.insert(token("expired", userId, expiresAt = now.minusSeconds(60)))
        repository.insert(token("revoked", userId, expiresAt = now.plusSeconds(3600), revokedAt = now.minusSeconds(30).toString()))
        repository.insert(token("live", userId, expiresAt = now.plusSeconds(3600)))

        repository.deleteExpiredAndRevoked(now.toString())

        assertNull(repository.findByHash("hash-expired"))
        assertNull(repository.findByHash("hash-revoked"))
        assertNotNull(repository.findByHash("hash-live"))
    }

    @Test
    fun `deleteExpiredAndRevoked is a no-op when nothing is stale`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val clinics = ExposedClinicRepository(db)
        val clinicUsers = ExposedClinicUserRepository(db)
        AdminBootstrap.ensureAdminExists(clinics, clinicUsers, "admin@clinic.local", "admin-password")
        val userId = clinicUsers.findByEmail("admin@clinic.local")!!.id
        val repository = ExposedRefreshTokenRepository(db)
        val now = Instant.now()
        repository.insert(token("live", userId, expiresAt = now.plusSeconds(3600)))

        repository.deleteExpiredAndRevoked(now.toString())

        assertEquals("hash-live", repository.findByHash("hash-live")?.tokenHash)
    }
}
