package com.clinicsystem.identity.roles

import com.clinicsystem.identity.IdentityTestSupport
import com.clinicsystem.identity.user.UserRole
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlinx.coroutines.test.runTest

class RoleTemplateServiceTest {

    private fun newService(): RoleTemplateService {
        val (db, _) = IdentityTestSupport.freshDatabase()
        return RoleTemplateService(ExposedRoleTemplateRepository(db))
    }

    @Test
    fun `getTemplate returns null for a role nobody has customized yet`() = runTest {
        val service = newService()
        assertNull(service.getTemplate("c1", UserRole.DOCTOR))
    }

    @Test
    fun `upsertTemplate inserts on first call`() = runTest {
        val service = newService()
        val saved = service.upsertTemplate("c1", UserRole.RECEPTION, listOf("patients", "queue"))
        assertEquals(listOf("patients", "queue"), saved.permissions)
        assertEquals(saved, service.getTemplate("c1", UserRole.RECEPTION))
    }

    @Test
    fun `upsertTemplate overwrites in place on a later call, one row per clinic and role`() = runTest {
        val service = newService()
        service.upsertTemplate("c1", UserRole.RECEPTION, listOf("patients"))
        val updated = service.upsertTemplate("c1", UserRole.RECEPTION, listOf("patients", "queue", "notes"))
        assertEquals(listOf("patients", "queue", "notes"), updated.permissions)
        assertEquals(1, service.listTemplates("c1").size)
    }

    @Test
    fun `templates for different clinics do not collide`() = runTest {
        val service = newService()
        service.upsertTemplate("c1", UserRole.DOCTOR, listOf("patients"))
        service.upsertTemplate("c2", UserRole.DOCTOR, listOf("queue"))
        assertEquals(listOf("patients"), service.getTemplate("c1", UserRole.DOCTOR)?.permissions)
        assertEquals(listOf("queue"), service.getTemplate("c2", UserRole.DOCTOR)?.permissions)
    }

    @Test
    fun `listTemplates only returns roles the clinic has customized`() = runTest {
        val service = newService()
        service.upsertTemplate("c1", UserRole.DOCTOR, listOf("patients"))
        service.upsertTemplate("c1", UserRole.RECEPTION, listOf("queue"))
        val templates = service.listTemplates("c1")
        assertEquals(2, templates.size)
        assertEquals(setOf(UserRole.DOCTOR, UserRole.RECEPTION), templates.map { it.role }.toSet())
    }
}
