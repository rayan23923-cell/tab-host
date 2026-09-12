package com.tabhost.server.database.migration

import java.sql.Connection
import javax.sql.DataSource
import org.slf4j.LoggerFactory

/**
 * Applies pending [Migration]s in version order, tracking what has already run in a
 * `schema_migrations` table so re-running on an already-migrated database is a no-op.
 *
 * Deliberately hand-rolled instead of pulling in Flyway: SQLite support in third-party
 * migration tools has historically been inconsistent, and this is simple enough (create
 * tracking table, diff applied versions, run each pending script in its own transaction)
 * that owning it outright is less risk than depending on it.
 */
class MigrationRunner(private val dataSource: DataSource) {
    private val logger = LoggerFactory.getLogger(MigrationRunner::class.java)

    fun migrate(migrations: List<Migration>) {
        val ordered = migrations.sortedBy { it.version }
        require(ordered.map { it.version }.distinct().size == ordered.size) {
            "Duplicate migration versions detected: ${ordered.map { it.version }}"
        }

        dataSource.connection.use { connection ->
            ensureMigrationsTable(connection)
            val applied = appliedVersions(connection)

            for (migration in ordered) {
                if (migration.version in applied) {
                    logger.debug("Skipping already-applied migration V{} ({})", migration.version, migration.name)
                    continue
                }
                applyMigration(connection, migration)
            }
        }
    }

    private fun ensureMigrationsTable(connection: Connection) {
        connection.createStatement().use { statement ->
            statement.execute(
                """
                CREATE TABLE IF NOT EXISTS schema_migrations (
                    version    INTEGER PRIMARY KEY,
                    name       TEXT NOT NULL,
                    applied_at TEXT NOT NULL
                )
                """.trimIndent(),
            )
        }
    }

    private fun appliedVersions(connection: Connection): Set<Int> {
        connection.createStatement().use { statement ->
            statement.executeQuery("SELECT version FROM schema_migrations").use { resultSet ->
                val versions = mutableSetOf<Int>()
                while (resultSet.next()) {
                    versions += resultSet.getInt("version")
                }
                return versions
            }
        }
    }

    private fun applyMigration(connection: Connection, migration: Migration) {
        logger.info("Applying migration V{}: {}", migration.version, migration.name)
        val previousAutoCommit = connection.autoCommit
        connection.autoCommit = false
        try {
            connection.createStatement().use { statement ->
                // Naive statement splitting: fine for the plain CREATE TABLE/INSERT DDL used so
                // far. Revisit (e.g. a real SQL statement splitter) before any migration needs a
                // semicolon inside a string literal or a trigger body.
                migration.sql.split(";")
                    .map { it.trim() }
                    .filter { it.isNotEmpty() }
                    .forEach { statement.execute(it) }
            }
            connection.prepareStatement(
                "INSERT INTO schema_migrations (version, name, applied_at) VALUES (?, ?, ?)",
            ).use { statement ->
                statement.setInt(1, migration.version)
                statement.setString(2, migration.name)
                statement.setString(3, java.time.Instant.now().toString())
                statement.executeUpdate()
            }
            connection.commit()
        } catch (cause: Exception) {
            connection.rollback()
            throw IllegalStateException("Migration V${migration.version} (${migration.name}) failed", cause)
        } finally {
            connection.autoCommit = previousAutoCommit
        }
    }
}
