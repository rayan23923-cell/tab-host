package com.tabhost.server.identity.rbac

interface RbacRepository {
    suspend fun listRoles(): List<Role>
    suspend fun findRoleByName(name: String): Role?
    suspend fun findRoleById(id: String): Role?
    suspend fun insertRole(role: Role)

    suspend fun listPermissions(): List<Permission>

    suspend fun grantPermissionToRole(roleId: String, permissionId: String)
    suspend fun listPermissionsForRole(roleId: String): List<Permission>

    suspend fun assignRoleToUser(userId: String, roleId: String)
    suspend fun listRolesForUser(userId: String): List<Role>

    /** The union of every permission code granted by every role the user holds. */
    suspend fun effectivePermissionCodes(userId: String): Set<String>
}
