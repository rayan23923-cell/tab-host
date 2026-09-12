package com.clinicsystem.laboratory

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class LabRequestServiceTest {

    private fun newService(): LabRequestService {
        val db = LaboratoryTestSupport.freshDatabase()
        return LabRequestService(ExposedLabRequestRepository(db))
    }

    private suspend fun LabRequestService.create(clinicId: String = "c1", patientId: String = "p1") = createRequest(
        clinicId = clinicId,
        patientId = patientId,
        patientName = "Sam",
        testIdsJson = """["t1"]""",
        groupId = null,
        groupName = null,
        type = "single",
        date = "2026-01-01T00:00:00Z",
        requestedByDoctorId = "doc1",
        requestedByDoctorName = "Dr. A",
        basePrice = 20.0,
        totalPrice = 20.0,
        discount = 0.0,
    )

    @Test
    fun `creating a request defaults status to pending and payment to unpaid`() = runTest {
        val service = newService()
        val request = service.create()
        assertEquals("pending", request.status)
        assertEquals("unpaid", request.paymentStatus)
        assertEquals(request, service.getRequest(request.id))
    }

    @Test
    fun `getRequest throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getRequest("nope") }
    }

    @Test
    fun `updateRequest can complete a request with results`() = runTest {
        val service = newService()
        val request = service.create()

        val updated = service.updateRequest(request.id) {
            it.copy(status = "completed", resultsJson = """{"t1":"5.2"}""", sentToAccountant = true)
        }

        assertEquals("completed", updated.status)
        assertEquals("""{"t1":"5.2"}""", updated.resultsJson)
        assertEquals(true, updated.sentToAccountant)
    }

    @Test
    fun `deleteRequest removes it`() = runTest {
        val service = newService()
        val request = service.create()
        service.deleteRequest(request.id)
        assertFailsWith<AppException.NotFound> { service.getRequest(request.id) }
    }

    @Test
    fun `listRequests only returns requests for the given clinic`() = runTest {
        val service = newService()
        service.create(clinicId = "c1")
        service.create(clinicId = "c2")
        assertEquals(1, service.listRequests("c1").size)
    }
}
