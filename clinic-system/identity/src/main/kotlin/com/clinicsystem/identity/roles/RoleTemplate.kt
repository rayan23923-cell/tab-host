package com.clinicsystem.identity.roles

import com.clinicsystem.identity.user.UserRole

/**
 * The default set of feature codes a [com.clinicsystem.identity.user.UserRole] grants within one
 * clinic — what the Flutter client calls a "role template" (`PermissionProvider._roleTemplates`).
 *
 * Only a clinic's own *customizations* live here: the exhaustive factory-default template for
 * each of the 9 roles (which screens/tabs a fresh "Doctor" or "Reception" account sees) stays
 * defined once, client-side, in `PermissionProvider._loadRoleTemplates()` — duplicating that
 * long, frequently-adjusted list on the server too would just be two copies to keep in sync, for
 * a big data blob the server never interprets. A clinic that saves a customized template gets a
 * row here; a role nobody has customized yet simply has no row, and the client falls back to its
 * own built-in default, exactly like `CosmeticSettings`/`PharmacySettings`-style "one row per
 * clinic, absent means not customized" resources elsewhere in this codebase.
 */
data class RoleTemplate(
    val clinicId: String,
    val role: UserRole,
    val permissions: List<String>,
)
