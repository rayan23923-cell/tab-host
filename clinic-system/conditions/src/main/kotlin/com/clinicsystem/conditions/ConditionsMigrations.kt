package com.clinicsystem.conditions

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object ConditionsMigrations {
    private val entries = listOf(
        MigrationEntry(version = 11, name = "conditions", fileName = "V11__conditions.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
