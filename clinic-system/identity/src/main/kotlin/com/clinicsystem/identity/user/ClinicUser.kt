package com.clinicsystem.identity.user

/**
 * A staff account, scoped to one [com.clinicsystem.identity.clinic.Clinic].
 *
 * [permissions] is a denormalized list of feature codes stored directly on the user — matching
 * the Flutter client's own `ClinicUser.permissions: List<String>` exactly, rather than a
 * Role/Permission junction table: the client already treats permissions as "whatever this one
 * user was granted", never as a live join against a shared role definition, so modelling it any
 * other way here would just be extra machinery the client never asked for.
 *
 * [canAccess] mirrors the client's own `PermissionProvider.canAccess`: an ADMIN (or a user
 * explicitly granted the `"admin"` feature code) can do anything; everyone else needs the
 * specific feature code in their own [permissions] list.
 *
 * [profileImage] holds the storage path of an uploaded avatar (see `UserProfileImageStorage`),
 * not a public URL — the API route computes the servable URL from it. Null means no avatar has
 * been uploaded. [profileImageContentType] is the MIME type of that stored file, needed to serve
 * it back with the right `Content-Type` header (the file on disk carries no extension, same
 * convention as `PatientFile`).
 */
data class ClinicUser(
    val id: String,
    val clinicId: String,
    val username: String,
    val email: String,
    val passwordHash: String,
    val defaultRole: UserRole,
    val permissions: List<String>,
    val isSuperAdmin: Boolean,
    val isActive: Boolean,
    val language: String,
    val profileImage: String?,
    val profileImageContentType: String?,
    val createdAt: String,
    val updatedAt: String,
) {
    fun canAccess(featureCode: String): Boolean =
        defaultRole == UserRole.ADMIN || permissions.contains("admin") || permissions.contains(featureCode)
}
