package com.clinicsystem.conditions

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class MedicalConditionServiceTest {

    private fun newService(): MedicalConditionService {
        val db = ConditionsTestSupport.freshDatabase()
        return MedicalConditionService(ExposedMedicalConditionRepository(db))
    }

    private suspend fun MedicalConditionService.create(clinicId: String = "c1", name: String = "Diabetes") =
        createCondition(clinicId = clinicId, name = name, category = "Chronic", imagePath = null, isLocked = false)

    @Test
    fun `creating a condition stores the given category`() = runTest {
        val service = newService()
        val condition = service.create()
        assertEquals("Chronic", condition.category)
        assertEquals(condition, service.getCondition(condition.id))
    }

    @Test
    fun `getCondition throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getCondition("nope") }
    }

    @Test
    fun `deleteCondition removes it`() = runTest {
        val service = newService()
        val condition = service.create()
        service.deleteCondition(condition.id)
        assertFailsWith<AppException.NotFound> { service.getCondition(condition.id) }
    }

    @Test
    fun `listConditions only returns conditions for the given clinic`() = runTest {
        val service = newService()
        service.create(clinicId = "c1", name = "A")
        service.create(clinicId = "c2", name = "B")
        assertEquals(1, service.listConditions("c1").size)
    }
}
