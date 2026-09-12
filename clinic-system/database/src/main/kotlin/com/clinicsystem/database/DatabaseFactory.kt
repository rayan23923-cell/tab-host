package com.clinicsystem.database

import javax.sql.DataSource
import org.jetbrains.exposed.v1.jdbc.Database

/**
 * Wraps Exposed's [Database] handle so repositories share one connection to it via
 * `suspendTransaction(db) { ... }`, instead of each repository wiring Exposed up itself.
 */
object DatabaseFactory {
    fun connect(dataSource: DataSource): Database = Database.connect(dataSource)
}
