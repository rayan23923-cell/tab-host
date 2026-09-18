package com.clinicsystem.patients

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class ExposedPatientRepositoryTest {

    private fun samplePatient(id: String, clinicId: String = "c1", isArchived: Boolean = false) = Patient(
        id = id,
        clinicId = clinicId,
        name = "Jane Doe",
        age = "35",
        sex = "female",
        phone = "0770",
        address = "Baghdad",
        email = "jane@example.com",
        medicalHistory = "",
        allergies = "",
        currentMedications = "",
        chiefComplaint = "",
        diagnosis = "",
        additionalExamNotes = "",
        maritalStatus = "Single",
        isPregnant = false,
        occupation = "",
        referralDoctor = "",
        drugSensitivity = "",
        appointmentDoctor = "",
        appointmentDoctorId = null,
        appointmentStatus = "pending",
        appointmentNotes = "",
        appointmentRoom = null,
        isArchived = isArchived,
        createdById = null,
        sharedWithDoctorIds = emptyList(),
        nextVisit = null,
        nextVisitEnd = null,
        clinicalDataJson = """{"dentalChart":{"11":"healthy"}}""",
        createdAt = "2026-01-01T00:00:00Z",
        updatedAt = "2026-01-01T00:00:00Z",
    )

    @Test
    fun `inserts and finds a patient by id, round-tripping the clinical data blob`() = runTest {
        val db = PatientsTestSupport.freshDatabase()
        val repository = ExposedPatientRepository(db)

        val patient = samplePatient("p1")
        repository.insert(patient)

        assertEquals(patient, repository.findById("p1"))
        assertNull(repository.findById("nope"))
    }

    @Test
    fun `listForClinic excludes archived patients by default and includes them on request`() = runTest {
        val db = PatientsTestSupport.freshDatabase()
        val repository = ExposedPatientRepository(db)

        repository.insert(samplePatient("p1", isArchived = false))
        repository.insert(samplePatient("p2", isArchived = true))

        assertEquals(listOf("p1"), repository.listForClinic("c1").map { it.id })
        assertEquals(setOf("p1", "p2"), repository.listForClinic("c1", includeArchived = true).map { it.id }.toSet())
    }

    @Test
    fun `listForClinic never returns another clinic's patients`() = runTest {
        val db = PatientsTestSupport.freshDatabase()
        val repository = ExposedPatientRepository(db)

        repository.insert(samplePatient("p1", clinicId = "c1"))
        repository.insert(samplePatient("p2", clinicId = "c2"))

        assertEquals(listOf("p1"), repository.listForClinic("c1").map { it.id })
    }

    @Test
    fun `update changes mutable fields`() = runTest {
        val db = PatientsTestSupport.freshDatabase()
        val repository = ExposedPatientRepository(db)

        val patient = samplePatient("p1")
        repository.insert(patient)

        repository.update(patient.copy(name = "Jane R. Doe", isArchived = true))

        val reloaded = repository.findById("p1")!!
        assertEquals("Jane R. Doe", reloaded.name)
        assertTrue(reloaded.isArchived)
    }
}
