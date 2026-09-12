package com.tabhost.server.identity

import com.tabhost.server.database.migration.Migration
import com.tabhost.server.database.migration.MigrationEntry
import com.tabhost.server.database.migration.MigrationLoader

/** Migrations owned by this module. `:api` concatenates this with every other module's list. */
object IdentityMigrations {
    private val entries = listOf(
        MigrationEntry(version = 2, name = "identity", fileName = "V2__identity.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
