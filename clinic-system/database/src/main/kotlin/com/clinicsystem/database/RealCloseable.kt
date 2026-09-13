package com.clinicsystem.database

/**
 * Distinguishes "this JDBC caller is done with the connection" (its regular
 * [java.sql.Connection.close], called by Exposed after every transaction as if returning a
 * pooled connection) from "the server process is shutting down, actually release the physical
 * connection now". [SingleConnectionDataSource] hands out one physical connection for the whole
 * server lifetime, so its connection must treat plain `close()` as a no-op — actually closing the
 * one shared handle there would pull it out from under any other in-flight transaction (confirmed
 * on a real device as `SQLiteException: attempt to re-open an already-closed object` under
 * concurrent traffic). [SingleConnectionDataSource.close] uses this to reach the real teardown
 * instead.
 */
interface RealCloseable {
    fun realClose()
}
