package com.clinicsystem.identity.roles

import org.jetbrains.exposed.v1.core.Table

/** One row per clinic *and* role that has ever been customized — see [RoleTemplate]'s KDoc for
 * why a role without a row simply isn't "customized yet" rather than "has zero permissions". */
object RoleTemplatesTable : Table("role_templates") {
    val clinicId = varchar("clinic_id", 36)
    val role = varchar("role", 32)
    // Comma-joined feature codes — same convention as ClinicUsersTable.permissionsCsv.
    val permissionsCsv = text("permissions_csv").default("")

    override val primaryKey = PrimaryKey(clinicId, role)
}
