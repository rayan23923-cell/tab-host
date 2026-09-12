package com.tabhost.server.api.routes

import com.tabhost.server.api.dto.CreateUserRequest
import com.tabhost.server.api.dto.UserResponse
import com.tabhost.server.api.plugins.requirePermission
import com.tabhost.server.core.error.AppException
import com.tabhost.server.core.id.Ids
import com.tabhost.server.identity.auth.JwtService
import com.tabhost.server.identity.auth.PasswordHasher
import com.tabhost.server.identity.rbac.RbacRepository
import com.tabhost.server.identity.user.User
import com.tabhost.server.identity.user.UserRepository
import io.ktor.http.HttpStatusCode
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.route
import java.time.Instant

private const val PERMISSION_USERS_MANAGE = "users.manage"
private const val MIN_PASSWORD_LENGTH = 8

fun Route.userRoutes(users: UserRepository, rbac: RbacRepository, jwtService: JwtService) {
    route("/api/v1/users") {
        get {
            call.requirePermission(jwtService, rbac, PERMISSION_USERS_MANAGE)
            val response = users.listAll().map { it.toResponse(rbac) }
            call.respond(response)
        }

        post {
            call.requirePermission(jwtService, rbac, PERMISSION_USERS_MANAGE)
            val request = call.receive<CreateUserRequest>()

            if (request.username.isBlank()) {
                throw AppException.Validation(code = "INVALID_USERNAME", message = "Username must not be blank")
            }
            if (request.password.length < MIN_PASSWORD_LENGTH) {
                throw AppException.Validation(
                    code = "PASSWORD_TOO_SHORT",
                    message = "Password must be at least $MIN_PASSWORD_LENGTH characters",
                )
            }
            if (users.findByUsername(request.username) != null) {
                throw AppException.Conflict(code = "USERNAME_TAKEN", message = "Username is already in use")
            }

            val now = Instant.now().toString()
            val user = User(
                id = Ids.newId(),
                username = request.username,
                passwordHash = PasswordHasher.hash(request.password),
                fullName = request.fullName,
                isActive = true,
                createdAt = now,
                updatedAt = now,
            )
            users.insert(user)

            for (roleName in request.roleNames) {
                val role = rbac.findRoleByName(roleName)
                    ?: throw AppException.Validation(code = "UNKNOWN_ROLE", message = "No such role: $roleName")
                rbac.assignRoleToUser(user.id, role.id)
            }

            call.respond(HttpStatusCode.Created, user.toResponse(rbac))
        }
    }
}

private suspend fun User.toResponse(rbac: RbacRepository) = UserResponse(
    id = id,
    username = username,
    fullName = fullName,
    isActive = isActive,
    roles = rbac.listRolesForUser(id).map { it.name },
)
