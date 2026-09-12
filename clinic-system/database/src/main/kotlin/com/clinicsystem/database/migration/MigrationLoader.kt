package com.clinicsystem.database.migration

/**
 * Reads migration SQL text from the classpath. The list of (version, name, resource) entries
 * is explicit and hand-maintained in each module's `Migrations` object rather than discovered
 * by scanning the classpath — simpler to reason about, and every new migration is a deliberate
 * one-line addition.
 */
object MigrationLoader {
    fun load(entries: List<MigrationEntry>): List<Migration> = entries.map { entry ->
        val resourcePath = "db/migration/${entry.fileName}"
        val sql = requireNotNull(javaClass.classLoader.getResourceAsStream(resourcePath)) {
            "Missing migration resource: $resourcePath"
        }.bufferedReader().use { it.readText() }

        Migration(version = entry.version, name = entry.name, sql = sql)
    }
}

data class MigrationEntry(val version: Int, val name: String, val fileName: String)
