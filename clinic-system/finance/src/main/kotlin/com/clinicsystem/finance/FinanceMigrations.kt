package com.clinicsystem.finance

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object FinanceMigrations {
    private val entries = listOf(
        MigrationEntry(version = 6, name = "finance", fileName = "V6__finance.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
