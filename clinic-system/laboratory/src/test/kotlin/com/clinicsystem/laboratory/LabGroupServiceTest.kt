package com.clinicsystem.laboratory

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class LabGroupServiceTest {

    private fun newService(): LabGroupService {
        val db = LaboratoryTestSupport.freshDatabase()
        return LabGroupService(ExposedLabGroupRepository(db))
    }

    private suspend fun LabGroupService.create(clinicId: String = "c1") = createGroup(
        clinicId = clinicId,
        name = "Checkup Bundle",
        type = "group",
        price = 50.0,
        description = "Basic checkup bundle",
        testIdsJson = """["t1","t2"]""",
    )

    @Test
    fun `creating a group stores the given test ids`() = runTest {
        val service = newService()
        val group = service.create()
        assertEquals("""["t1","t2"]""", group.testIdsJson)
        assertEquals(group, service.getGroup(group.id))
    }

    @Test
    fun `getGroup throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getGroup("nope") }
    }

    @Test
    fun `deleteGroup removes it`() = runTest {
        val service = newService()
        val group = service.create()
        service.deleteGroup(group.id)
        assertFailsWith<AppException.NotFound> { service.getGroup(group.id) }
    }

    @Test
    fun `listGroups only returns groups for the given clinic`() = runTest {
        val service = newService()
        service.create(clinicId = "c1")
        service.create(clinicId = "c2")
        assertEquals(1, service.listGroups("c1").size)
    }
}
