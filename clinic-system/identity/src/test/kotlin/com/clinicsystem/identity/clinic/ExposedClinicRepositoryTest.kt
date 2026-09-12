package com.clinicsystem.identity.clinic

import com.clinicsystem.identity.IdentityTestSupport
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlinx.coroutines.test.runTest

class ExposedClinicRepositoryTest {

    @Test
    fun `inserts and finds a clinic by id`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val repository = ExposedClinicRepository(db)

        val clinic = Clinic(
            id = "c1",
            name = "Downtown Dental",
            isActive = true,
            address = "123 Main St",
            phone = "0770",
            settingsJson = "{}",
            createdAt = "2026-01-01T00:00:00Z",
        )
        repository.insert(clinic)

        assertEquals(clinic, repository.findById("c1"))
        assertNull(repository.findById("nope"))
    }

    @Test
    fun `update changes mutable fields`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val repository = ExposedClinicRepository(db)

        val clinic = Clinic("c1", "Downtown Dental", true, "", "", "{}", "t")
        repository.insert(clinic)

        repository.update(clinic.copy(name = "Uptown Dental", isActive = false))

        val reloaded = repository.findById("c1")!!
        assertEquals("Uptown Dental", reloaded.name)
        assertEquals(false, reloaded.isActive)
    }

    @Test
    fun `count and listAll reflect inserted clinics`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val repository = ExposedClinicRepository(db)

        assertEquals(0, repository.count())
        repository.insert(Clinic("c1", "A", true, "", "", "{}", "t"))
        repository.insert(Clinic("c2", "B", true, "", "", "{}", "t"))

        assertEquals(2, repository.count())
        assertEquals(2, repository.listAll().size)
    }
}
