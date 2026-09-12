package com.clinicsystem.identity.user

import com.clinicsystem.identity.IdentityTestSupport
import com.clinicsystem.identity.clinic.Clinic
import com.clinicsystem.identity.clinic.ExposedClinicRepository
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class ExposedClinicUserRepositoryTest {

    private suspend fun ensureClinic(db: org.jetbrains.exposed.v1.jdbc.Database, clinicId: String) {
        ExposedClinicRepository(db).insert(
            Clinic(clinicId, "Test Clinic", true, "", "", "{}", "2026-01-01T00:00:00Z"),
        )
    }

    @Test
    fun `inserts and finds a clinic user by id and email, round-tripping permissions`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        ensureClinic(db, "c1")
        val repository = ExposedClinicUserRepository(db)

        val user = ClinicUser(
            id = "u1",
            clinicId = "c1",
            username = "dr.smith",
            email = "smith@clinic.local",
            passwordHash = "hashed",
            defaultRole = UserRole.DENTIST,
            permissions = listOf("patients", "queue", "notes"),
            isSuperAdmin = false,
            isActive = true,
            language = "en",
            profileImage = null,
            profileImageContentType = null,
            createdAt = "t",
            updatedAt = "t",
        )
        repository.insert(user)

        assertEquals(user, repository.findById("u1"))
        assertEquals(user, repository.findByEmail("smith@clinic.local"))
        assertNull(repository.findByEmail("nobody@clinic.local"))
    }

    @Test
    fun `a user with no permissions round-trips to an empty list, not a list with a blank entry`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        ensureClinic(db, "c1")
        val repository = ExposedClinicUserRepository(db)

        val user = ClinicUser("u1", "c1", "a", "a@clinic.local", "h", UserRole.RECEPTION, emptyList(), false, true, "en", null, null, "t", "t")
        repository.insert(user)

        assertEquals(emptyList(), repository.findById("u1")!!.permissions)
    }

    @Test
    fun `canAccess grants everything to ADMIN and only granted features to everyone else`() {
        val admin = ClinicUser("u1", "c1", "a", "a@x", "h", UserRole.ADMIN, emptyList(), false, true, "en", null, null, "t", "t")
        assertTrue(admin.canAccess("anything"))

        val reception = ClinicUser("u2", "c1", "b", "b@x", "h", UserRole.RECEPTION, listOf("queue"), false, true, "en", null, null, "t", "t")
        assertTrue(reception.canAccess("queue"))
        assertFalse(reception.canAccess("pharmacy"))
    }

    @Test
    fun `listForClinic only returns users for that clinic`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        ensureClinic(db, "c1")
        ensureClinic(db, "c2")
        val repository = ExposedClinicUserRepository(db)

        repository.insert(ClinicUser("u1", "c1", "a", "a@x", "h", UserRole.DOCTOR, emptyList(), false, true, "en", null, null, "t", "t"))
        repository.insert(ClinicUser("u2", "c2", "b", "b@x", "h", UserRole.DOCTOR, emptyList(), false, true, "en", null, null, "t", "t"))

        val clinicOneUsers = repository.listForClinic("c1")
        assertEquals(1, clinicOneUsers.size)
        assertEquals("u1", clinicOneUsers.single().id)
    }

    @Test
    fun `update changes mutable fields`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        ensureClinic(db, "c1")
        val repository = ExposedClinicUserRepository(db)

        val user = ClinicUser("u1", "c1", "a", "a@x", "h", UserRole.DOCTOR, listOf("patients"), false, true, "en", null, null, "t", "t")
        repository.insert(user)

        repository.update(user.copy(isActive = false, permissions = listOf("patients", "queue")))

        val reloaded = repository.findById("u1")!!
        assertFalse(reloaded.isActive)
        assertEquals(listOf("patients", "queue"), reloaded.permissions)
    }
}
