package com.tabhost.server.database

import javax.sql.DataSource
import org.slf4j.LoggerFactory

/** Cheap connectivity probe used by the `/health` endpoint. */
object DatabaseHealth {
    private val logger = LoggerFactory.getLogger(DatabaseHealth::class.java)

    fun isUp(dataSource: DataSource): Boolean = try {
        dataSource.connection.use { connection ->
            connection.createStatement().use { statement ->
                statement.executeQuery("SELECT 1").use { it.next() }
            }
        }
    } catch (cause: Exception) {
        logger.error("Database health check failed", cause)
        false
    }
}
