package com.clinicsystem.laboratory

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object LaboratoryMigrations {
    private val entries = listOf(
        MigrationEntry(version = 8, name = "laboratory", fileName = "V8__laboratory.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
