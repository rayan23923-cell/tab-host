package com.clinicsystem.database

import java.io.PrintWriter
import java.sql.Connection
import java.sql.Driver
import java.sql.SQLException
import java.sql.SQLFeatureNotSupportedException
import java.util.Properties
import java.util.logging.Logger
import javax.sql.DataSource

/**
 * A [DataSource] that hands out the same physical [Connection] every time, created once via
 * direct [Driver] instantiation rather than [java.sql.DriverManager] (several JDBC drivers used
 * outside a full desktop JVM, including this project's own Android bridge, are never registered
 * with `DriverManager`). See [com.clinicsystem.core.config.AppConfig.useConnectionPool]'s doc
 * comment for why this exists instead of HikariCP for those drivers.
 *
 * This is deliberately not a real pool: it exists only for `useConnectionPool = false`, which
 * is only set for a driver whose runtime `java.sql.Connection` doesn't support HikariCP's own
 * (JDBC 4.1) connection setup calls — and `:database` already runs SQLite with a
 * `maximumPoolSize` of 1 even with a real pool, so a single reused connection changes nothing
 * about the concurrency model.
 */
class SingleConnectionDataSource(
    private val driverClassName: String,
    private val jdbcUrl: String,
) : DataSource, AutoCloseable {

    @Volatile
    private var connection: Connection? = null

    @Synchronized
    override fun getConnection(): Connection {
        val existing = connection
        if (existing != null && !existing.isClosed) return existing

        @Suppress("UNCHECKED_CAST")
        val driverClass = Class.forName(driverClassName) as Class<Driver>
        val driver = driverClass.getDeclaredConstructor().newInstance()
        val created = driver.connect(jdbcUrl, Properties())
            ?: throw SQLException("Driver $driverClassName did not accept URL $jdbcUrl")
        connection = created
        return created
    }

    override fun getConnection(username: String?, password: String?): Connection = getConnection()

    /**
     * Real shutdown, as opposed to the [Connection.close] every Exposed transaction calls on
     * its way out (a no-op on a [RealCloseable] connection — see that interface's doc comment).
     */
    @Synchronized
    override fun close() {
        val existing = connection ?: return
        connection = null
        if (existing is RealCloseable) existing.realClose() else existing.close()
    }

    override fun getLogWriter(): PrintWriter? = null
    override fun setLogWriter(out: PrintWriter?) {}
    override fun getLoginTimeout(): Int = 0
    override fun setLoginTimeout(seconds: Int) {}
    override fun getParentLogger(): Logger = throw SQLFeatureNotSupportedException()

    override fun <T : Any?> unwrap(iface: Class<T>?): T {
        if (iface != null && iface.isInstance(this)) @Suppress("UNCHECKED_CAST") return this as T
        throw SQLException("Not a wrapper for $iface")
    }
    override fun isWrapperFor(iface: Class<*>?): Boolean = iface?.isInstance(this) == true
}
