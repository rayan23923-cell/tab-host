package com.tabhost.server.patients

import com.tabhost.server.database.migration.Migration
import com.tabhost.server.database.migration.MigrationEntry
import com.tabhost.server.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object PatientMigrations {
    private val entries = listOf(
        MigrationEntry(version = 4, name = "patients", fileName = "V4__patients.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
