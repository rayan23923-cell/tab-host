package com.tabhost.server.patients.patient

import com.tabhost.server.patients.PatientsTestSupport
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlinx.coroutines.test.runTest

class ExposedPatientRepositoryTest {

    @Test
    fun `inserts and finds a patient by id`() = runTest {
        val repository = ExposedPatientRepository(PatientsTestSupport.freshDatabase())
        val patient = Patient("p1", "John Doe", "1990-01-01", Gender.MALE, "N123", true, "t", "t")

        repository.insert(patient)

        assertEquals(patient, repository.findById("p1"))
        assertNull(repository.findById("does-not-exist"))
    }

    @Test
    fun `update changes fields and listAll reflects it`() = runTest {
        val repository = ExposedPatientRepository(PatientsTestSupport.freshDatabase())
        val patient = Patient("p1", "John Doe", "1990-01-01", Gender.MALE, "N123", true, "t", "t")
        repository.insert(patient)

        repository.update(patient.copy(fullName = "John A. Doe", isActive = false, updatedAt = "later"))

        val reloaded = repository.findById("p1")!!
        assertEquals("John A. Doe", reloaded.fullName)
        assertEquals(false, reloaded.isActive)
        assertEquals(1, repository.listAll().size)
    }
}
