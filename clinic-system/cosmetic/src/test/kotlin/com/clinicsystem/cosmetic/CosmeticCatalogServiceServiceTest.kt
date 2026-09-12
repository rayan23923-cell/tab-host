package com.clinicsystem.cosmetic

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class CosmeticCatalogServiceServiceTest {

    private fun newService(): CosmeticCatalogServiceService {
        val db = CosmeticTestSupport.freshDatabase()
        return CosmeticCatalogServiceService(ExposedCosmeticCatalogServiceRepository(db))
    }

    private suspend fun CosmeticCatalogServiceService.newService(clinicId: String = "c1") = createService(
        clinicId = clinicId,
        name = "Full Face Laser",
        type = "laser",
        price = 150000.0,
        cost = 40000.0,
        doctorPercentage = 0.3,
    )

    @Test
    fun `creating a catalog service stores it`() = runTest {
        val service = newService()
        val entry = service.newService()
        assertEquals("Full Face Laser", entry.name)
        assertEquals(entry, service.getService(entry.id))
    }

    @Test
    fun `getService throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getService("nope") }
    }

    @Test
    fun `updateService changes price and cost`() = runTest {
        val service = newService()
        val entry = service.newService()
        val updated = service.updateService(entry.id) { it.copy(price = 175000.0, cost = 45000.0) }
        assertEquals(175000.0, updated.price)
        assertEquals(45000.0, updated.cost)
    }

    @Test
    fun `deleteService removes it`() = runTest {
        val service = newService()
        val entry = service.newService()
        service.deleteService(entry.id)
        assertFailsWith<AppException.NotFound> { service.getService(entry.id) }
    }

    @Test
    fun `listServices only returns services for the given clinic`() = runTest {
        val service = newService()
        service.newService(clinicId = "c1")
        service.newService(clinicId = "c2")
        assertEquals(1, service.listServices("c1").size)
    }
}
