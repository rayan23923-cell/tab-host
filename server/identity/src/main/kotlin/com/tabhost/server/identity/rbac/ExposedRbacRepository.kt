package com.tabhost.server.identity.rbac

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.core.inList
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.insertIgnore
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction

class ExposedRbacRepository(private val database: Database) : RbacRepository {

    override suspend fun listRoles(): List<Role> = query {
        RolesTable.selectAll().map(::toRole)
    }

    override suspend fun findRoleByName(name: String): Role? = query {
        RolesTable.selectAll().where { RolesTable.name eq name }.map(::toRole).singleOrNull()
    }

    override suspend fun findRoleById(id: String): Role? = query {
        RolesTable.selectAll().where { RolesTable.id eq id }.map(::toRole).singleOrNull()
    }

    override suspend fun insertRole(role: Role) {
        query {
            RolesTable.insert {
                it[id] = role.id
                it[name] = role.name
                it[description] = role.description
            }
        }
    }

    override suspend fun listPermissions(): List<Permission> = query {
        PermissionsTable.selectAll().map(::toPermission)
    }

    override suspend fun grantPermissionToRole(roleId: String, permissionId: String) {
        query {
            RolePermissionsTable.insertIgnore {
                it[RolePermissionsTable.roleId] = roleId
                it[RolePermissionsTable.permissionId] = permissionId
            }
        }
    }

    override suspend fun listPermissionsForRole(roleId: String): List<Permission> = query {
        (RolePermissionsTable innerJoin PermissionsTable)
            .selectAll()
            .where { RolePermissionsTable.roleId eq roleId }
            .map(::toPermission)
    }

    override suspend fun assignRoleToUser(userId: String, roleId: String) {
        query {
            UserRolesTable.insertIgnore {
                it[UserRolesTable.userId] = userId
                it[UserRolesTable.roleId] = roleId
            }
        }
    }

    override suspend fun listRolesForUser(userId: String): List<Role> = query {
        (UserRolesTable innerJoin RolesTable)
            .selectAll()
            .where { UserRolesTable.userId eq userId }
            .map(::toRole)
    }

    override suspend fun effectivePermissionCodes(userId: String): Set<String> = query {
        val roleIds = UserRolesTable.selectAll().where { UserRolesTable.userId eq userId }.map { it[UserRolesTable.roleId] }
        if (roleIds.isEmpty()) {
            emptySet()
        } else {
            (RolePermissionsTable innerJoin PermissionsTable)
                .selectAll()
                .where { RolePermissionsTable.roleId inList roleIds }
                .map { it[PermissionsTable.code] }
                .toSet()
        }
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toRole(row: ResultRow) = Role(
        id = row[RolesTable.id],
        name = row[RolesTable.name],
        description = row[RolesTable.description],
    )

    private fun toPermission(row: ResultRow) = Permission(
        id = row[PermissionsTable.id],
        code = row[PermissionsTable.code],
        description = row[PermissionsTable.description],
    )
}
