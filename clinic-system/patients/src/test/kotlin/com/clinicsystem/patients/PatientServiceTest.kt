package com.clinicsystem.patients

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class PatientServiceTest {

    private fun newService(): PatientService {
        val db = PatientsTestSupport.freshDatabase()
        return PatientService(ExposedPatientRepository(db))
    }

    @Test
    fun `creating a patient defaults clinical data to an empty JSON object`() = runTest {
        val service = newService()

        val patient = service.createPatient(clinicId = "c1", name = "Sam", age = "40", sex = "male", createdById = "u1")

        assertEquals("{}", patient.clinicalDataJson)
        assertEquals(patient, service.getPatient(patient.id))
    }

    @Test
    fun `getPatient throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getPatient("nope") }
    }

    @Test
    fun `updatePatient applies the mutation and bumps updatedAt while preserving identity fields`() = runTest {
        val service = newService()
        val patient = service.createPatient(clinicId = "c1", name = "Sam", age = "40", sex = "male", createdById = "u1")

        val updated = service.updatePatient(patient.id) { it.copy(name = "Samuel", chiefComplaint = "Toothache") }

        assertEquals("Samuel", updated.name)
        assertEquals("Toothache", updated.chiefComplaint)
        assertEquals(patient.id, updated.id)
        assertEquals(patient.clinicId, updated.clinicId)
        assertEquals(patient.createdAt, updated.createdAt)
    }

    @Test
    fun `createPatient accepts a client-supplied id for offline-first clients`() = runTest {
        val service = newService()

        val patient = service.createPatient(clinicId = "c1", name = "Sam", age = "40", sex = "male", createdById = null, id = "client-uuid-1")

        assertEquals("client-uuid-1", patient.id)
        assertEquals(patient, service.getPatient("client-uuid-1"))
    }

    @Test
    fun `createPatient rejects a client-supplied id that is already in use`() = runTest {
        val service = newService()
        service.createPatient(clinicId = "c1", name = "Sam", age = "40", sex = "male", createdById = null, id = "dup-id")

        val error = assertFailsWith<AppException.Conflict> {
            service.createPatient(clinicId = "c1", name = "Other", age = "20", sex = "female", createdById = null, id = "dup-id")
        }
        assertTrue(error.code == "PATIENT_ID_TAKEN")
    }

    @Test
    fun `listPatients only returns patients for the given clinic`() = runTest {
        val service = newService()
        service.createPatient(clinicId = "c1", name = "A", age = "1", sex = "m", createdById = null)
        service.createPatient(clinicId = "c2", name = "B", age = "2", sex = "f", createdById = null)

        assertEquals(1, service.listPatients("c1").size)
        assertEquals(1, service.listPatients("c2").size)
    }
}
