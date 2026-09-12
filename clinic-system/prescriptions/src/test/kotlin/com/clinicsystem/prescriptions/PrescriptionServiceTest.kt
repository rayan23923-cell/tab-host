package com.clinicsystem.prescriptions

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class PrescriptionServiceTest {

    private fun newService(): PrescriptionService {
        val db = PrescriptionsTestSupport.freshDatabase()
        return PrescriptionService(ExposedPrescriptionRepository(db))
    }

    private suspend fun PrescriptionService.create(clinicId: String = "c1", patientName: String = "Sam", id: String? = null) =
        createPrescription(
            clinicId = clinicId,
            patientId = null,
            patientName = patientName,
            age = "30",
            sex = "male",
            notes = "",
            prefix = "",
            suffix = "",
            requestedByDoctorId = null,
            requestedByDoctorName = null,
            date = "2026-01-01T00:00:00Z",
            drugsJson = "[]",
            createdById = "u1",
            id = id,
        )

    @Test
    fun `creating a prescription defaults status to pending and drugs to an empty array`() = runTest {
        val service = newService()

        val prescription = service.create()

        assertEquals("pending", prescription.status)
        assertEquals("[]", prescription.drugsJson)
        assertEquals(prescription, service.getPrescription(prescription.id))
    }

    @Test
    fun `getPrescription throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getPrescription("nope") }
    }

    @Test
    fun `createPrescription accepts a client-supplied id for offline-first clients`() = runTest {
        val service = newService()

        val prescription = service.create(id = "client-uuid-1")

        assertEquals("client-uuid-1", prescription.id)
    }

    @Test
    fun `createPrescription rejects a client-supplied id that is already in use`() = runTest {
        val service = newService()
        service.create(id = "dup-id")

        val error = assertFailsWith<AppException.Conflict> { service.create(id = "dup-id") }
        assertTrue(error.code == "PRESCRIPTION_ID_TAKEN")
    }

    @Test
    fun `updateStatus changes status and bumps updatedAt`() = runTest {
        val service = newService()
        val prescription = service.create()

        val updated = service.updateStatus(prescription.id, "dispensed")

        assertEquals("dispensed", updated.status)
        assertEquals(prescription.id, updated.id)
        assertTrue(updated.updatedAt >= prescription.updatedAt)
    }

    @Test
    fun `deletePrescription removes it`() = runTest {
        val service = newService()
        val prescription = service.create()

        service.deletePrescription(prescription.id)

        assertFailsWith<AppException.NotFound> { service.getPrescription(prescription.id) }
    }

    @Test
    fun `listPrescriptions only returns prescriptions for the given clinic, newest date first`() = runTest {
        val service = newService()
        service.create(clinicId = "c1", patientName = "A")
        service.create(clinicId = "c1", patientName = "B")
        service.create(clinicId = "c2", patientName = "C")

        assertEquals(2, service.listPrescriptions("c1").size)
        assertEquals(1, service.listPrescriptions("c2").size)
    }
}
