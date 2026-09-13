package com.clinicsystem.database

import com.clinicsystem.core.config.AppConfig
import com.zaxxer.hikari.HikariConfig
import com.zaxxer.hikari.HikariDataSource
import java.io.File
import javax.sql.DataSource

/**
 * Builds the pooled [DataSource] the rest of the server depends on.
 *
 * Only this factory knows about SQLite specifically. Moving to PostgreSQL later means
 * changing [AppConfig] (a JDBC URL + driver instead of a file path) and this one function —
 * nothing above the database layer (repositories, use cases, API) needs to change.
 */
object DataSourceFactory {

    /** SQLite busy timeout: how long a connection waits on a lock before failing, in ms. */
    private const val BUSY_TIMEOUT_MILLIS = 5_000

    fun create(config: AppConfig): DataSource {
        File(config.databasePath).absoluteFile.parentFile?.mkdirs()

        // sqlite-jdbc (and this project's own Android bridge driver) read these query
        // parameters as PRAGMAs applied to every new physical connection:
        //  - foreign_keys=on: SQLite disables FK enforcement by default even when the
        //    schema declares REFERENCES — without this, orphaned rows are silently possible.
        //  - journal_mode=WAL: readers no longer block behind a writer holding the file
        //    lock (the default rollback-journal mode locks the whole file on any write).
        //  - busy_timeout: a lock conflict waits and retries instead of failing immediately.
        val jdbcUrl = "jdbc:sqlite:${config.databasePath}" +
            "?foreign_keys=on&journal_mode=WAL&busy_timeout=$BUSY_TIMEOUT_MILLIS"

        if (!config.useConnectionPool) {
            return SingleConnectionDataSource(config.jdbcDriverClassName, jdbcUrl)
        }

        val hikariConfig = HikariConfig().apply {
            this.jdbcUrl = jdbcUrl
            driverClassName = config.jdbcDriverClassName
            // SQLite allows only one writer at a time; a single pooled connection avoids
            // "database is locked" errors under concurrent requests. Raise this when the
            // underlying database becomes PostgreSQL, which handles concurrent writers fine.
            maximumPoolSize = 1
            isAutoCommit = true
            poolName = "clinicsystem-sqlite-pool"
            // How long a caller waits for the single connection to free up before it gets an
            // error instead of hanging forever; a bounded, safe failure beats an unbounded wait.
            connectionTimeout = 10_000
            // HikariCP's default 30-minute connection retirement exists to dodge database-side
            // idle/lifetime limits that don't apply to an embedded SQLite file — retiring and
            // reopening it needlessly is pure downside here, so keep the one connection forever.
            maxLifetime = 0
        }

        return HikariDataSource(hikariConfig)
    }
}
