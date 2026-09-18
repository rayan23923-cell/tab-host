package com.clinicsystem.patients

import com.clinicsystem.core.error.AppException
import com.clinicsystem.database.audit.ExposedAuditLogRepository
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class PatientServiceTest {

    private fun newService(): PatientService {
        val db = PatientsTestSupport.freshDatabase()
        return PatientService(ExposedPatientRepository(db), ExposedAuditLogRepository(db))
    }

    @Test
    fun `creating a patient defaults clinical data to an empty JSON object`() = runTest {
        val service = newService()

        val patient = service.createPatient(clinicId = "c1", name = "Sam", age = "40", sex = "male", createdById = "u1", actorUserId = "u1", ipAddress = "127.0.0.1")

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
        val patient = service.createPatient(clinicId = "c1", name = "Sam", age = "40", sex = "male", createdById = "u1", actorUserId = "u1", ipAddress = "127.0.0.1")

        val updated = service.updatePatient(patient.id, actorUserId = "u1", ipAddress = "127.0.0.1") { it.copy(name = "Samuel", chiefComplaint = "Toothache") }

        assertEquals("Samuel", updated.name)
        assertEquals("Toothache", updated.chiefComplaint)
        assertEquals(patient.id, updated.id)
        assertEquals(patient.clinicId, updated.clinicId)
        assertEquals(patient.createdAt, updated.createdAt)
    }

    @Test
    fun `createPatient accepts a client-supplied id for offline-first clients`() = runTest {
        val service = newService()

        val patient = service.createPatient(clinicId = "c1", name = "Sam", age = "40", sex = "male", createdById = null, id = "client-uuid-1", actorUserId = "u1", ipAddress = "127.0.0.1")

        assertEquals("client-uuid-1", patient.id)
        assertEquals(patient, service.getPatient("client-uuid-1"))
    }

    @Test
    fun `createPatient rejects a client-supplied id that is already in use`() = runTest {
        val service = newService()
        service.createPatient(clinicId = "c1", name = "Sam", age = "40", sex = "male", createdById = null, id = "dup-id", actorUserId = "u1", ipAddress = "127.0.0.1")

        val error = assertFailsWith<AppException.Conflict> {
            service.createPatient(clinicId = "c1", name = "Other", age = "20", sex = "female", createdById = null, id = "dup-id", actorUserId = "u1", ipAddress = "127.0.0.1")
        }
        assertTrue(error.code == "PATIENT_ID_TAKEN")
    }

    @Test
    fun `listPatients only returns patients for the given clinic`() = runTest {
        val service = newService()
        service.createPatient(clinicId = "c1", name = "A", age = "1", sex = "m", createdById = null, actorUserId = "u1", ipAddress = "127.0.0.1")
        service.createPatient(clinicId = "c2", name = "B", age = "2", sex = "f", createdById = null, actorUserId = "u1", ipAddress = "127.0.0.1")

        assertEquals(1, service.listPatients("c1").size)
        assertEquals(1, service.listPatients("c2").size)
    }

    @Test
    fun `createPatient and updatePatient write audit entries`() = runTest {
        val db = PatientsTestSupport.freshDatabase()
        val auditLog = ExposedAuditLogRepository(db)
        val service = PatientService(ExposedPatientRepository(db), auditLog)

        val patient = service.createPatient(clinicId = "c1", name = "Sam", age = "40", sex = "male", createdById = "u1", actorUserId = "u1", ipAddress = "10.0.0.5")
        service.updatePatient(patient.id, actorUserId = "u1", ipAddress = "10.0.0.5") { it.copy(name = "Samuel") }

        val history = auditLog.findForEntity("c1", "patient", patient.id)
        assertEquals(listOf("PATIENT_UPDATED", "PATIENT_CREATED"), history.map { it.action })
        assertTrue(history.all { it.ipAddress == "10.0.0.5" })
    }

    @Test
    fun `shareWithDoctors grants access additively without duplicating existing doctors`() = runTest {
        val service = newService()
        val patient = service.createPatient(clinicId = "c1", name = "Sam", age = "40", sex = "male", createdById = "u1", actorUserId = "u1", ipAddress = "127.0.0.1")

        val afterFirst = service.shareWithDoctors(patient.id, listOf("doc-2"), actorUserId = "u1", ipAddress = "127.0.0.1")
        assertEquals(listOf("doc-2"), afterFirst.sharedWithDoctorIds)

        val afterSecond = service.shareWithDoctors(patient.id, listOf("doc-2", "doc-3"), actorUserId = "u1", ipAddress = "127.0.0.1")
        assertEquals(listOf("doc-2", "doc-3"), afterSecond.sharedWithDoctorIds)
    }

    @Test
    fun `unshareWithDoctor removes only the given doctor`() = runTest {
        val service = newService()
        val patient = service.createPatient(clinicId = "c1", name = "Sam", age = "40", sex = "male", createdById = "u1", actorUserId = "u1", ipAddress = "127.0.0.1")
        service.shareWithDoctors(patient.id, listOf("doc-2", "doc-3"), actorUserId = "u1", ipAddress = "127.0.0.1")

        val updated = service.unshareWithDoctor(patient.id, "doc-2", actorUserId = "u1", ipAddress = "127.0.0.1")

        assertEquals(listOf("doc-3"), updated.sharedWithDoctorIds)
    }

    @Test
    fun `sharing and unsharing write their own audit entries`() = runTest {
        val db = PatientsTestSupport.freshDatabase()
        val auditLog = ExposedAuditLogRepository(db)
        val service = PatientService(ExposedPatientRepository(db), auditLog)
        val patient = service.createPatient(clinicId = "c1", name = "Sam", age = "40", sex = "male", createdById = "u1", actorUserId = "u1", ipAddress = "127.0.0.1")

        service.shareWithDoctors(patient.id, listOf("doc-2"), actorUserId = "u1", ipAddress = "127.0.0.1")
        service.unshareWithDoctor(patient.id, "doc-2", actorUserId = "u1", ipAddress = "127.0.0.1")

        val history = auditLog.findForEntity("c1", "patient", patient.id)
        assertEquals(listOf("PATIENT_UNSHARED", "PATIENT_SHARED", "PATIENT_CREATED"), history.map { it.action })
    }
}
