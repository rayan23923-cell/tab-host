package com.tabhost.server.api.routes

import com.tabhost.server.api.dto.CreateRoleRequest
import com.tabhost.server.api.dto.GrantPermissionRequest
import com.tabhost.server.api.dto.PermissionResponse
import com.tabhost.server.api.dto.RoleResponse
import com.tabhost.server.api.plugins.requirePermission
import com.tabhost.server.core.error.AppException
import com.tabhost.server.core.id.Ids
import com.tabhost.server.identity.auth.JwtService
import com.tabhost.server.identity.rbac.RbacRepository
import com.tabhost.server.identity.rbac.Role
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.route

private const val PERMISSION_USERS_MANAGE = "users.manage"

fun Route.roleRoutes(rbac: RbacRepository, jwtService: JwtService) {
    route("/api/v1/roles") {
        get {
            call.requirePermission(jwtService, rbac, PERMISSION_USERS_MANAGE)
            call.respond(rbac.listRoles().map { it.toResponse(rbac) })
        }

        post {
            call.requirePermission(jwtService, rbac, PERMISSION_USERS_MANAGE)
            val request = call.receive<CreateRoleRequest>()

            if (rbac.findRoleByName(request.name) != null) {
                throw AppException.Conflict(code = "ROLE_EXISTS", message = "A role named '${request.name}' already exists")
            }

            val role = Role(id = Ids.newId(), name = request.name, description = request.description)
            rbac.insertRole(role)
            call.respond(HttpStatusCode.Created, role.toResponse(rbac))
        }

        post("/{id}/permissions") {
            call.requirePermission(jwtService, rbac, PERMISSION_USERS_MANAGE)
            val roleId = call.parameters["id"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing role id")
            val role = rbac.findRoleById(roleId)
                ?: throw AppException.NotFound(code = "ROLE_NOT_FOUND", message = "No such role")

            val request = call.receive<GrantPermissionRequest>()
            val permission = rbac.listPermissions().find { it.code == request.permissionCode }
                ?: throw AppException.Validation(code = "UNKNOWN_PERMISSION", message = "No such permission: ${request.permissionCode}")

            rbac.grantPermissionToRole(role.id, permission.id)
            call.respond(role.toResponse(rbac))
        }
    }

    route("/api/v1/permissions") {
        get {
            call.requirePermission(jwtService, rbac, PERMISSION_USERS_MANAGE)
            call.respond(
                rbac.listPermissions().map { PermissionResponse(it.id, it.code, it.description) },
            )
        }
    }
}

private suspend fun Role.toResponse(rbac: RbacRepository) = RoleResponse(
    id = id,
    name = name,
    description = description,
    permissions = rbac.listPermissionsForRole(id).map { it.code },
)
