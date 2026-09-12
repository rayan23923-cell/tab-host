package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class PharmacyCategoryServiceTest {

    private fun newService(): PharmacyCategoryService {
        val db = PharmacyTestSupport.freshDatabase()
        return PharmacyCategoryService(ExposedPharmacyCategoryRepository(db))
    }

    @Test
    fun `creating a category stores it under its type`() = runTest {
        val service = newService()
        service.createCategory("c1", "form", "Tablet")
        assertEquals(listOf("Tablet"), service.listCategories("c1", "form").map { it.name })
    }

    @Test
    fun `form and drug categories with the same name do not collide`() = runTest {
        val service = newService()
        service.createCategory("c1", "form", "Other")
        service.createCategory("c1", "drug", "Other")
        assertEquals(1, service.listCategories("c1", "form").size)
        assertEquals(1, service.listCategories("c1", "drug").size)
    }

    @Test
    fun `creating a duplicate name for the same clinic and type throws Conflict`() = runTest {
        val service = newService()
        service.createCategory("c1", "form", "Tablet")
        assertFailsWith<AppException.Conflict> { service.createCategory("c1", "form", "Tablet") }
    }

    @Test
    fun `renameCategory changes the name in place`() = runTest {
        val service = newService()
        service.createCategory("c1", "drug", "Analgesic")
        val renamed = service.renameCategory("c1", "drug", "Analgesic", "Analgesics")
        assertEquals("Analgesics", renamed.name)
        assertEquals(listOf("Analgesics"), service.listCategories("c1", "drug").map { it.name })
    }

    @Test
    fun `renameCategory throws NotFound for an unknown old name`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.renameCategory("c1", "form", "nope", "new") }
    }

    @Test
    fun `deleteCategory removes it`() = runTest {
        val service = newService()
        service.createCategory("c1", "form", "Syrup")
        service.deleteCategory("c1", "form", "Syrup")
        assertEquals(0, service.listCategories("c1", "form").size)
    }

    @Test
    fun `listCategories only returns categories for the given clinic`() = runTest {
        val service = newService()
        service.createCategory("c1", "form", "Tablet")
        service.createCategory("c2", "form", "Capsule")
        assertEquals(1, service.listCategories("c1", "form").size)
    }
}
