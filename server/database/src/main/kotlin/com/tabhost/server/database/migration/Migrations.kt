package com.tabhost.server.database.migration

/**
 * The full, ordered set of migrations known to this build. Each phase that adds tables
 * appends its own entries here (and its own `Vn__description.sql` resource file) — never
 * edits an already-applied entry.
 */
object Migrations {
    private val entries = listOf(
        MigrationEntry(version = 1, name = "init_schema_info", fileName = "V1__init_schema_info.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
