package com.tabhost.server.identity.rbac

import com.tabhost.server.identity.user.UsersTable
import org.jetbrains.exposed.v1.core.Table

object RolesTable : Table("roles") {
    val id = varchar("id", 36)
    val name = varchar("name", 100).uniqueIndex()
    val description = varchar("description", 500)

    override val primaryKey = PrimaryKey(id)
}

object PermissionsTable : Table("permissions") {
    val id = varchar("id", 36)
    val code = varchar("code", 100).uniqueIndex()
    val description = varchar("description", 500)

    override val primaryKey = PrimaryKey(id)
}

/** Which permissions a role grants. A permission with no row here is not meaningfully checkable. */
object RolePermissionsTable : Table("role_permissions") {
    val roleId = reference("role_id", RolesTable.id)
    val permissionId = reference("permission_id", PermissionsTable.id)

    override val primaryKey = PrimaryKey(roleId, permissionId)
}

/** Which roles a user holds. A user's effective permissions are the union of all their roles'. */
object UserRolesTable : Table("user_roles") {
    val userId = reference("user_id", UsersTable.id)
    val roleId = reference("role_id", RolesTable.id)

    override val primaryKey = PrimaryKey(userId, roleId)
}
