package com.clinicsystem.pharmacy

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object PharmacyMigrations {
    private val entries = listOf(
        MigrationEntry(version = 10, name = "pharmacy", fileName = "V10__pharmacy.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
