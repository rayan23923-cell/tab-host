package com.clinicsystem.xray

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object XRayMigrations {
    private val entries = listOf(
        MigrationEntry(version = 9, name = "xray", fileName = "V9__xray.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
