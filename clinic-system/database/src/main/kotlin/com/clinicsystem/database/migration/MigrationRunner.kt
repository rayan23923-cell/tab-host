package com.clinicsystem.database.migration

import java.security.MessageDigest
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
 *
 * Every applied migration's SQL is fingerprinted (SHA-256) and the fingerprint is checked
 * again on every later run: if a migration file changes after it was already applied to a
 * real database, that's schema drift nobody meant, and it's better to refuse to start than
 * to silently run in a state nobody can reason about.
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
            val applied = appliedChecksums(connection)

            for (migration in ordered) {
                val checksum = checksumOf(migration.sql)
                val appliedChecksum = applied[migration.version]
                when {
                    appliedChecksum == null -> applyMigration(connection, migration, checksum)
                    appliedChecksum != checksum -> throw IllegalStateException(
                        "Migration V${migration.version} (${migration.name}) has changed since it was applied: " +
                            "its content no longer matches what is recorded in schema_migrations. " +
                            "Never edit an already-applied migration — add a new one instead.",
                    )
                    else -> logger.debug("Skipping already-applied migration V{} ({})", migration.version, migration.name)
                }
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
                    checksum   TEXT NOT NULL DEFAULT '',
                    applied_at TEXT NOT NULL
                )
                """.trimIndent(),
            )
        }
    }

    private fun appliedChecksums(connection: Connection): Map<Int, String> {
        connection.createStatement().use { statement ->
            statement.executeQuery("SELECT version, checksum FROM schema_migrations").use { resultSet ->
                val checksums = mutableMapOf<Int, String>()
                while (resultSet.next()) {
                    checksums[resultSet.getInt("version")] = resultSet.getString("checksum")
                }
                return checksums
            }
        }
    }

    private fun applyMigration(connection: Connection, migration: Migration, checksum: String) {
        logger.info("Applying migration V{}: {}", migration.version, migration.name)
        val previousAutoCommit = connection.autoCommit
        connection.autoCommit = false
        try {
            // Naive statement splitting: fine for the plain CREATE TABLE/INSERT DDL used so far.
            // Line comments are stripped first so a semicolon inside one can't be mistaken for a
            // statement terminator (executing the resulting comment-only fragment has been
            // observed to make sqlite-jdbc throw a spurious "prepared statement has been
            // finalized" SQLException — a lesson carried over from the tab-host server project).
            // Revisit (e.g. a real SQL statement splitter) before any migration needs a
            // semicolon inside a string literal or a trigger body.
            stripLineComments(migration.sql).split(";")
                .map { it.trim() }
                .filter { it.isNotEmpty() }
                .forEach { sql -> connection.createStatement().use { it.execute(sql) } }
            connection.prepareStatement(
                "INSERT INTO schema_migrations (version, name, checksum, applied_at) VALUES (?, ?, ?, ?)",
            ).use { statement ->
                statement.setInt(1, migration.version)
                statement.setString(2, migration.name)
                statement.setString(3, checksum)
                statement.setString(4, java.time.Instant.now().toString())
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

    /** Strips `-- ...` line comments so a semicolon inside one can't be mistaken for a statement terminator. */
    private fun stripLineComments(sql: String): String =
        sql.lineSequence().joinToString("\n") { line ->
            val commentIndex = line.indexOf("--")
            if (commentIndex >= 0) line.substring(0, commentIndex) else line
        }

    private fun checksumOf(sql: String): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(sql.toByteArray(Charsets.UTF_8))
        return digest.joinToString(separator = "") { "%02x".format(it) }
    }
}
