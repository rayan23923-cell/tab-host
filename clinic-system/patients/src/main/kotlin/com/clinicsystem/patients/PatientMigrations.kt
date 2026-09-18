package com.clinicsystem.patients

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object PatientMigrations {
    private val entries = listOf(
        MigrationEntry(version = 3, name = "patients", fileName = "V3__patients.sql"),
        MigrationEntry(version = 16, name = "patient_files", fileName = "V16__patient_files.sql"),
        MigrationEntry(version = 24, name = "patient_case_sharing", fileName = "V24__patient_case_sharing.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
