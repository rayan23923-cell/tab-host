package com.tabhost.server.identity.auth

import com.tabhost.server.core.id.Ids
import com.tabhost.server.identity.rbac.RbacRepository
import com.tabhost.server.identity.user.User
import com.tabhost.server.identity.user.UserRepository
import java.time.Instant
import org.slf4j.LoggerFactory

/** Ensures the system always has at least one account able to manage users, roles and permissions. */
object AdminBootstrap {
    private val logger = LoggerFactory.getLogger(AdminBootstrap::class.java)
    const val DEFAULT_ADMIN_USERNAME = "admin"
    private const val ADMIN_ROLE_ID = "role-admin"

    /** No-op once any user exists — this only ever creates the very first account. */
    suspend fun ensureAdminExists(users: UserRepository, rbac: RbacRepository, bootstrapPassword: String) {
        if (users.count() > 0) return

        val now = Instant.now().toString()
        val admin = User(
            id = Ids.newId(),
            username = DEFAULT_ADMIN_USERNAME,
            passwordHash = PasswordHasher.hash(bootstrapPassword),
            fullName = "System Administrator",
            isActive = true,
            createdAt = now,
            updatedAt = now,
        )
        users.insert(admin)
        rbac.assignRoleToUser(admin.id, ADMIN_ROLE_ID)

        logger.warn(
            "No users existed yet: created the default admin account (username='{}'). " +
                "Log in and change its password immediately. Set ADMIN_BOOTSTRAP_PASSWORD " +
                "explicitly before running outside development.",
            DEFAULT_ADMIN_USERNAME,
        )
    }
}
