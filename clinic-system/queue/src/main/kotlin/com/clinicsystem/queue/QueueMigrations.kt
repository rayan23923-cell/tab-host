package com.clinicsystem.queue

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object QueueMigrations {
    private val entries = listOf(
        MigrationEntry(version = 7, name = "queue", fileName = "V7__queue.sql"),
        MigrationEntry(version = 23, name = "queue_windows", fileName = "V23__queue_windows.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
