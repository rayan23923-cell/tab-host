package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class PharmacyBoxServiceTest {

    private fun newService(): PharmacyBoxService {
        val db = PharmacyTestSupport.freshDatabase()
        return PharmacyBoxService(ExposedPharmacyBoxRepository(db))
    }

    @Test
    fun `creating a box stores it`() = runTest {
        val service = newService()
        service.createBox("c1", "Box A")
        assertEquals(listOf("Box A"), service.listBoxes("c1").map { it.name })
    }

    @Test
    fun `creating a duplicate name for the same clinic throws Conflict`() = runTest {
        val service = newService()
        service.createBox("c1", "Box A")
        assertFailsWith<AppException.Conflict> { service.createBox("c1", "Box A") }
    }

    @Test
    fun `renameBox changes the name in place`() = runTest {
        val service = newService()
        service.createBox("c1", "Shelf 1")
        val renamed = service.renameBox("c1", "Shelf 1", "Shelf 1A")
        assertEquals("Shelf 1A", renamed.name)
        assertEquals(listOf("Shelf 1A"), service.listBoxes("c1").map { it.name })
    }

    @Test
    fun `renameBox throws NotFound for an unknown old name`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.renameBox("c1", "nope", "new") }
    }

    @Test
    fun `deleteBox removes it`() = runTest {
        val service = newService()
        service.createBox("c1", "Box B")
        service.deleteBox("c1", "Box B")
        assertEquals(0, service.listBoxes("c1").size)
    }

    @Test
    fun `listBoxes only returns boxes for the given clinic, same name allowed in different clinics`() = runTest {
        val service = newService()
        service.createBox("c1", "Box A")
        service.createBox("c2", "Box A")
        assertEquals(1, service.listBoxes("c1").size)
        assertEquals(1, service.listBoxes("c2").size)
    }
}
