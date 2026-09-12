package com.clinicsystem.notes

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object NotesMigrations {
    private val entries = listOf(
        MigrationEntry(version = 12, name = "notes", fileName = "V12__notes.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
