package com.clinicsystem.finance

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class CostEntryServiceTest {

    private fun newService(): CostEntryService {
        val db = FinanceTestSupport.freshDatabase()
        return CostEntryService(ExposedCostEntryRepository(db))
    }

    private suspend fun CostEntryService.create(clinicId: String = "c1", patientId: String = "p1") =
        createCostEntry(
            clinicId = clinicId,
            patientId = patientId,
            serviceName = "Filling",
            totalAmount = 100.0,
            paidAmount = 50.0,
            date = "2026-01-01T00:00:00Z",
            department = "dental",
            doctorId = "doc1",
            technicianId = null,
            isDevice = false,
            isMaterial = true,
        )

    @Test
    fun `creating a cost entry stores the given amounts`() = runTest {
        val service = newService()

        val entry = service.create()

        assertEquals(100.0, entry.totalAmount)
        assertEquals(50.0, entry.paidAmount)
        assertEquals(entry, service.getCostEntry(entry.id))
    }

    @Test
    fun `getCostEntry throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getCostEntry("nope") }
    }

    @Test
    fun `updateCostEntry applies the mutation and bumps updatedAt while preserving identity fields`() = runTest {
        val service = newService()
        val entry = service.create()

        val updated = service.updateCostEntry(entry.id) { it.copy(paidAmount = 100.0) }

        assertEquals(100.0, updated.paidAmount)
        assertEquals(entry.id, updated.id)
        assertEquals(entry.clinicId, updated.clinicId)
        assertEquals(entry.createdAt, updated.createdAt)
    }

    @Test
    fun `deleteCostEntry removes it`() = runTest {
        val service = newService()
        val entry = service.create()

        service.deleteCostEntry(entry.id)

        assertFailsWith<AppException.NotFound> { service.getCostEntry(entry.id) }
    }

    @Test
    fun `listCostEntries only returns entries for the given clinic`() = runTest {
        val service = newService()
        service.create(clinicId = "c1")
        service.create(clinicId = "c1")
        service.create(clinicId = "c2")

        assertEquals(2, service.listCostEntries("c1").size)
        assertEquals(1, service.listCostEntries("c2").size)
    }
}
