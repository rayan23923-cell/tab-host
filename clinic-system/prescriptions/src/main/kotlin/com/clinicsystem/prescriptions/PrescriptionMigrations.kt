package com.clinicsystem.prescriptions

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object PrescriptionMigrations {
    private val entries = listOf(
        MigrationEntry(version = 5, name = "prescriptions", fileName = "V5__prescriptions.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
