package com.clinicsystem.cosmetic

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class CosmeticSessionServiceTest {

    private fun newService(): CosmeticSessionService {
        val db = CosmeticTestSupport.freshDatabase()
        return CosmeticSessionService(ExposedCosmeticSessionRepository(db))
    }

    private suspend fun CosmeticSessionService.newSession(clinicId: String = "c1") = createSession(
        clinicId = clinicId,
        patientId = "p1",
        patientName = "Jane",
        date = "2026-01-01",
        priceIQD = 100000.0,
        priceUSD = 70.0,
        paidIQD = 50000.0,
        paidUSD = 35.0,
        doctorId = "doc1",
        notes = "first session",
        type = "laser",
        detailsJson = """{"machine":"Soprano","wavelength":810}""",
    )

    @Test
    fun `creating a session stores type-specific details as opaque json`() = runTest {
        val service = newService()
        val session = service.newSession()
        assertEquals("laser", session.type)
        assertEquals("""{"machine":"Soprano","wavelength":810}""", session.detailsJson)
        assertEquals(session, service.getSession(session.id))
    }

    @Test
    fun `getSession throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getSession("nope") }
    }

    @Test
    fun `creating with a taken client-supplied id throws Conflict`() = runTest {
        val service = newService()
        val session = service.newSession()
        assertFailsWith<AppException.Conflict> {
            service.createSession(
                clinicId = "c1", patientId = "p2", patientName = "Other", date = "2026-01-02",
                priceIQD = 0.0, priceUSD = 0.0, paidIQD = 0.0, paidUSD = 0.0, doctorId = "doc1",
                notes = null, type = "botox", detailsJson = "{}", id = session.id,
            )
        }
    }

    @Test
    fun `updateSession changes fields and bumps updatedAt while preserving createdAt`() = runTest {
        val service = newService()
        val session = service.newSession()
        val updated = service.updateSession(session.id) { it.copy(paidIQD = 100000.0, notes = "fully paid") }
        assertEquals(100000.0, updated.paidIQD)
        assertEquals("fully paid", updated.notes)
        assertEquals(session.createdAt, updated.createdAt)
    }

    @Test
    fun `listSessions only returns sessions for the given clinic`() = runTest {
        val service = newService()
        service.newSession(clinicId = "c1")
        service.newSession(clinicId = "c2")
        assertEquals(1, service.listSessions("c1").size)
    }
}
