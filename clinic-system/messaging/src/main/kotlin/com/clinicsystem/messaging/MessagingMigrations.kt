package com.clinicsystem.messaging

import com.clinicsystem.database.migration.Migration
import com.clinicsystem.database.migration.MigrationEntry
import com.clinicsystem.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object MessagingMigrations {
    private val entries = listOf(
        MigrationEntry(version = 22, name = "messaging", fileName = "V22__messaging.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
