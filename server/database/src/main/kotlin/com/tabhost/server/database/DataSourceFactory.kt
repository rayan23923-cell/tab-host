package com.tabhost.server.database

import com.tabhost.server.core.config.AppConfig
import com.zaxxer.hikari.HikariConfig
import com.zaxxer.hikari.HikariDataSource
import java.io.File
import javax.sql.DataSource

/**
 * Builds the pooled [DataSource] the rest of the server depends on.
 *
 * Only this factory knows about SQLite specifically. Moving to PostgreSQL later
 * means changing [AppConfig] (a JDBC URL + driver instead of a file path) and this
 * one function — nothing above the database layer (repositories, use cases, API)
 * needs to change.
 */
object DataSourceFactory {

    fun create(config: AppConfig): DataSource {
        File(config.databasePath).absoluteFile.parentFile?.mkdirs()

        val hikariConfig = HikariConfig().apply {
            jdbcUrl = "jdbc:sqlite:${config.databasePath}"
            driverClassName = "org.sqlite.JDBC"
            // SQLite allows only one writer at a time; a single pooled connection avoids
            // "database is locked" errors under concurrent requests. Raise this when the
            // underlying database becomes PostgreSQL, which handles concurrent writers fine.
            maximumPoolSize = 1
            isAutoCommit = true
            poolName = "tabhost-sqlite-pool"
        }

        return HikariDataSource(hikariConfig)
    }
}
