package com.clinicsystem.xray

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class XRayRequestServiceTest {

    private fun newService(): XRayRequestService {
        val db = XRayTestSupport.freshDatabase()
        return XRayRequestService(ExposedXRayRequestRepository(db))
    }

    private suspend fun XRayRequestService.create(clinicId: String = "c1") = createRequest(
        clinicId = clinicId,
        patientId = "p1",
        patientName = "Sam",
        xrayTypeId = "t1",
        xrayTypeName = "Panoramic",
        category = "Dental",
        modality = "2D X-Ray",
        side = null,
        teethJson = null,
        arch = null,
        notes = "",
        date = "2026-01-01T00:00:00Z",
        withReport = false,
        totalPrice = 15.0,
        basePrice = 15.0,
        discount = 0.0,
        requestedByDoctorId = "doc1",
        requestedByDoctorName = "Dr. A",
    )

    @Test
    fun `creating a request defaults status to pending`() = runTest {
        val service = newService()
        val request = service.create()
        assertEquals("pending", request.status)
        assertEquals(request, service.getRequest(request.id))
    }

    @Test
    fun `getRequest throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getRequest("nope") }
    }

    @Test
    fun `updateRequest can complete a request with result files`() = runTest {
        val service = newService()
        val request = service.create()

        val updated = service.updateRequest(request.id) {
            it.copy(status = "completed", resultFilePathsJson = """["/local/a.png"]""", sentToAccountant = true)
        }

        assertEquals("completed", updated.status)
        assertEquals("""["/local/a.png"]""", updated.resultFilePathsJson)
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
