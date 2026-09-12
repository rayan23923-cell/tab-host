package com.clinicsystem.xray

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class XRayTypeServiceTest {

    private fun newService(): XRayTypeService {
        val db = XRayTestSupport.freshDatabase()
        return XRayTypeService(ExposedXRayTypeRepository(db))
    }

    private suspend fun XRayTypeService.create(clinicId: String = "c1", name: String = "Panoramic") = createType(
        clinicId = clinicId,
        name = name,
        category = "Dental",
        modality = "2D X-Ray",
        basePrice = 15.0,
        reportPrice = 5.0,
        extraJson = "{}",
    )

    @Test
    fun `creating a type stores the given prices`() = runTest {
        val service = newService()
        val type = service.create()
        assertEquals(15.0, type.basePrice)
        assertEquals(type, service.getType(type.id))
    }

    @Test
    fun `getType throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getType("nope") }
    }

    @Test
    fun `deleteType removes it`() = runTest {
        val service = newService()
        val type = service.create()
        service.deleteType(type.id)
        assertFailsWith<AppException.NotFound> { service.getType(type.id) }
    }

    @Test
    fun `listTypes only returns types for the given clinic`() = runTest {
        val service = newService()
        service.create(clinicId = "c1", name = "A")
        service.create(clinicId = "c2", name = "B")
        assertEquals(1, service.listTypes("c1").size)
    }
}
