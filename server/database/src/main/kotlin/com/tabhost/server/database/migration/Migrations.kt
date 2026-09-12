package com.tabhost.server.database.migration

/**
 * Migrations owned by the `:database` module itself (the baseline schema bookkeeping table).
 * Every other feature module (`:identity`, and later `:patients`, `:appointments`, ...) exposes
 * its own `object <Feature>Migrations { fun all(): List<Migration> }` next to its tables —
 * `:api` is the only place that concatenates them all, in dependency order, before running
 * [MigrationRunner]. `:database` never needs to know those modules exist.
 */
object DatabaseMigrations {
    private val entries = listOf(
        MigrationEntry(version = 1, name = "init_schema_info", fileName = "V1__init_schema_info.sql"),
        MigrationEntry(version = 3, name = "audit", fileName = "V3__audit.sql"),
    )

    fun all(): List<Migration> = MigrationLoader.load(entries)
}
