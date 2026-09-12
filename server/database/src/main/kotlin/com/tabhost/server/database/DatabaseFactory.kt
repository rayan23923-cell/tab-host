package com.tabhost.server.database

import javax.sql.DataSource
import org.jetbrains.exposed.v1.jdbc.Database

/**
 * Wraps Exposed's [Database] handle so repositories (from phase 2 onward) share one
 * connection to it via `transaction(db) { ... }`, instead of each repository wiring
 * Exposed up itself.
 */
object DatabaseFactory {
    fun connect(dataSource: DataSource): Database = Database.connect(dataSource)
}
