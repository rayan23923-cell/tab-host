package com.tabhost.server.identity.rbac

import com.tabhost.server.identity.IdentityTestSupport
import com.tabhost.server.identity.user.ExposedUserRepository
import com.tabhost.server.identity.user.User
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class ExposedRbacRepositoryTest {

    @Test
    fun `seeded ADMIN role grants every seeded permission`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val repository = ExposedRbacRepository(db)

        val adminRole = repository.findRoleByName("ADMIN")
        assertEquals("role-admin", adminRole?.id)

        val permissions = repository.listPermissionsForRole("role-admin").map { it.code }.toSet()
        assertTrue("patients.read" in permissions)
        assertTrue("users.manage" in permissions)
        assertEquals(repository.listPermissions().size, permissions.size)
    }

    @Test
    fun `assigning a role to a user surfaces its permissions as effective`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val rbac = ExposedRbacRepository(db)
        val users = ExposedUserRepository(db)

        users.insert(User("u1", "front.desk", "h", "Front Desk", true, "t", "t"))
        assertEquals(emptySet(), rbac.effectivePermissionCodes("u1"))

        val role = Role(id = "role-receptionist", name = "RECEPTIONIST", description = "Front desk")
        rbac.insertRole(role)
        val appointmentsRead = rbac.listPermissions().single { it.code == "appointments.read" }
        rbac.grantPermissionToRole(role.id, appointmentsRead.id)
        rbac.assignRoleToUser("u1", role.id)

        assertEquals(setOf("appointments.read"), rbac.effectivePermissionCodes("u1"))
        assertEquals(listOf(role), rbac.listRolesForUser("u1"))
    }

    @Test
    fun `a user with two roles gets the union of both roles' permissions`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val rbac = ExposedRbacRepository(db)
        val users = ExposedUserRepository(db)

        users.insert(User("u1", "supervisor", "h", "Supervisor", true, "t", "t"))
        rbac.assignRoleToUser("u1", "role-admin")

        val readOnlyRole = Role(id = "role-viewer", name = "VIEWER", description = "")
        rbac.insertRole(readOnlyRole)
        val reportsView = rbac.listPermissions().single { it.code == "reports.view" }
        rbac.grantPermissionToRole(readOnlyRole.id, reportsView.id)
        rbac.assignRoleToUser("u1", readOnlyRole.id)

        val effective = rbac.effectivePermissionCodes("u1")
        assertTrue("reports.view" in effective)
        assertTrue("users.manage" in effective)
    }
}
