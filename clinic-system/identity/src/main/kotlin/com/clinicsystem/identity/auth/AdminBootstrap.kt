package com.clinicsystem.identity.auth

import com.clinicsystem.core.id.Ids
import com.clinicsystem.identity.clinic.Clinic
import com.clinicsystem.identity.clinic.ClinicRepository
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.identity.user.UserRole
import java.time.Instant
import org.slf4j.LoggerFactory

/**
 * Ensures the system always has at least one clinic and one super-admin account able to set
 * everything else up. `main_clinic` as the bootstrap clinic's id matches the Flutter client's
 * own hard-coded default (`ClinicUser.clinicId` / `Patient.clinicId` both default to
 * `'main_clinic'`), so a client pointed at a freshly-bootstrapped server needs no extra
 * configuration to land in the right tenant.
 */
object AdminBootstrap {
    private val logger = LoggerFactory.getLogger(AdminBootstrap::class.java)
    const val DEFAULT_CLINIC_ID = "main_clinic"
    const val DEFAULT_ADMIN_USERNAME = "admin"

    /** No-op once any clinic user exists — this only ever creates the very first account. */
    suspend fun ensureAdminExists(
        clinics: ClinicRepository,
        clinicUsers: ClinicUserRepository,
        bootstrapEmail: String,
        bootstrapPassword: String,
    ) {
        if (clinicUsers.count() > 0) return

        val now = Instant.now().toString()
        if (clinics.findById(DEFAULT_CLINIC_ID) == null) {
            clinics.insert(
                Clinic(
                    id = DEFAULT_CLINIC_ID,
                    name = "Default Clinic",
                    isActive = true,
                    address = "",
                    phone = "",
                    settingsJson = "{}",
                    createdAt = now,
                ),
            )
        }

        val admin = ClinicUser(
            id = Ids.newId(),
            clinicId = DEFAULT_CLINIC_ID,
            username = DEFAULT_ADMIN_USERNAME,
            email = bootstrapEmail,
            passwordHash = PasswordHasher.hash(bootstrapPassword),
            defaultRole = UserRole.ADMIN,
            permissions = emptyList(),
            isSuperAdmin = true,
            isActive = true,
            language = "en",
            profileImage = null,
            profileImageContentType = null,
            createdAt = now,
            updatedAt = now,
        )
        clinicUsers.insert(admin)

        logger.warn(
            "No clinic users existed yet: created the default clinic ('{}') and a super-admin " +
                "account (email='{}'). Log in and change its password immediately. Set " +
                "ADMIN_BOOTSTRAP_EMAIL and ADMIN_BOOTSTRAP_PASSWORD explicitly before running " +
                "outside development.",
            DEFAULT_CLINIC_ID,
            bootstrapEmail,
        )
    }
}
