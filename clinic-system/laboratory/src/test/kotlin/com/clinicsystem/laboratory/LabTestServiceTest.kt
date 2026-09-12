package com.clinicsystem.laboratory

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class LabTestServiceTest {

    private fun newService(): LabTestService {
        val db = LaboratoryTestSupport.freshDatabase()
        return LabTestService(ExposedLabTestRepository(db))
    }

    private suspend fun LabTestService.create(clinicId: String = "c1", name: String = "CBC") = createTest(
        clinicId = clinicId,
        name = name,
        department = "Hematology",
        category = "Blood",
        sampleType = "Blood",
        unit = "cells/mcL",
        normalRange = "4.5-11.0",
        price = 10.0,
        inputType = "text",
        extraJson = "{}",
    )

    @Test
    fun `creating a test stores the given price and department`() = runTest {
        val service = newService()
        val test = service.create()
        assertEquals("Hematology", test.department)
        assertEquals(10.0, test.price)
        assertEquals(test, service.getTest(test.id))
    }

    @Test
    fun `getTest throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getTest("nope") }
    }

    @Test
    fun `updateTest applies the mutation while preserving identity fields`() = runTest {
        val service = newService()
        val test = service.create()
        val updated = service.updateTest(test.id) { it.copy(price = 15.0) }
        assertEquals(15.0, updated.price)
        assertEquals(test.id, updated.id)
    }

    @Test
    fun `deleteTest removes it`() = runTest {
        val service = newService()
        val test = service.create()
        service.deleteTest(test.id)
        assertFailsWith<AppException.NotFound> { service.getTest(test.id) }
    }

    @Test
    fun `listTests only returns tests for the given clinic`() = runTest {
        val service = newService()
        service.create(clinicId = "c1", name = "A")
        service.create(clinicId = "c2", name = "B")
        assertEquals(1, service.listTests("c1").size)
        assertEquals(1, service.listTests("c2").size)
    }
}
