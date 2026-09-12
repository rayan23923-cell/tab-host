package com.clinicsystem.cosmetic

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object CosmeticMigrations {
    private val entries = listOf(
        MigrationEntry(version = 13, name = "cosmetic", fileName = "V13__cosmetic.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
