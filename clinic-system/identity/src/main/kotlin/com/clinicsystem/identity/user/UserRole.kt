package com.clinicsystem.identity.user

/**
 * Fixed set of roles, matching the Flutter client's `UserRole` enum exactly (same names, same
 * order does not matter since this is stored as a string, not an ordinal). `ADMIN` always
 * bypasses permission checks entirely — see [ClinicUser.canAccess] and
 * `com.clinicsystem.api.plugins.requirePermission`.
 */
enum class UserRole {
    ADMIN,
    DOCTOR,
    RECEPTION,
    ACCOUNTANT,
    PHARMACIST,
    LABORATORY,
    COSMETIC,
    XRAY_TECHNICIAN,
    DENTIST,
}
