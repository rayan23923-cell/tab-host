package com.clinicsystem.identity

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object IdentityMigrations {
    private val entries = listOf(
        MigrationEntry(version = 2, name = "identity", fileName = "V2__identity.sql"),
        MigrationEntry(version = 15, name = "role_templates", fileName = "V15__role_templates.sql"),
        MigrationEntry(version = 17, name = "user_profile_image", fileName = "V17__user_profile_image.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
