package com.clinichost.app.jdbc

import android.database.sqlite.SQLiteDatabase
import java.sql.Connection
import java.sql.Driver
import java.sql.DriverPropertyInfo
import java.sql.SQLException
import java.util.Properties

/**
 * A minimal `java.sql.Driver` bridging `clinic-system`'s Exposed/HikariCP stack to Android's
 * native SQLite (`android.database.sqlite`), replacing the [org.sqldroid.SQLDroidDriver]
 * dependency this app shipped with originally.
 *
 * Why this exists: on a real device, SQLDroid's `connect()` never returned — not slow, an
 * outright hang that didn't even respect HikariCP's own `connectionTimeout`, pointing at a
 * non-interruptible native-level stall inside that (long-unmaintained) library. Rather than
 * depend on an unverified third-party binary, this implements only the JDBC surface
 * `clinic-system`'s own code actually calls (confirmed by reading `MigrationRunner` and
 * `DatabaseFactory` directly) against Android's own, actively-maintained SQLite binding —
 * everything else throws [java.sql.SQLFeatureNotSupportedException] so a genuinely missing call
 * fails loudly and traceably instead of hanging or misbehaving silently.
 *
 * Accepts the exact same `jdbc:sqlite:<path>?foreign_keys=on&journal_mode=WAL&busy_timeout=N`
 * URL shape `DataSourceFactory` already builds for the desktop JVM deployment (see
 * `AppConfig.jdbcDriverClassName`) — only the driver class name changes for this host app.
 */
class AndroidSqliteDriver : Driver {

    override fun connect(url: String?, info: Properties?): Connection? {
        if (url == null || !acceptsURL(url)) return null

        val withoutScheme = url.removePrefix(URL_PREFIX)
        val queryIndex = withoutScheme.indexOf('?')
        val path = if (queryIndex >= 0) withoutScheme.substring(0, queryIndex) else withoutScheme
        val query = if (queryIndex >= 0) withoutScheme.substring(queryIndex + 1) else ""
        val params = query.split('&').filter { it.isNotEmpty() }.associate { pair ->
            val (key, value) = pair.split('=', limit = 2).let { it[0] to it.getOrElse(1) { "" } }
            key to value
        }

        val db = try {
            SQLiteDatabase.openOrCreateDatabase(path, null)
        } catch (e: Exception) {
            throw SQLException("Failed to open Android SQLite database at $path", e)
        }

        try {
            if (params["foreign_keys"]?.equals("on", ignoreCase = true) == true) {
                db.setForeignKeyConstraintsEnabled(true)
            }
            if (params["journal_mode"]?.equals("WAL", ignoreCase = true) == true) {
                db.enableWriteAheadLogging()
            }
            // Deliberately not applying PRAGMA busy_timeout here: confirmed by testing on a real
            // device that `execSQL("PRAGMA busy_timeout=...")` hangs indefinitely once WAL is
            // enabled (isolated with step-by-step logging — every other step here returns
            // immediately). Android's own SQLiteDatabase already retries internally against its
            // own connection pool when a WAL reader/writer conflicts, which is what busy_timeout
            // exists to paper over at the raw-JDBC-driver level in the first place, so skipping
            // it does not reintroduce the "database is locked" risk it was added for.
        } catch (e: Exception) {
            db.close()
            throw SQLException("Failed to apply PRAGMA settings to Android SQLite database at $path", e)
        }

        return AndroidSqliteConnection(db)
    }

    override fun acceptsURL(url: String?): Boolean = url?.startsWith(URL_PREFIX) == true

    override fun getPropertyInfo(url: String?, info: Properties?): Array<DriverPropertyInfo> = emptyArray()
    override fun getMajorVersion(): Int = 1
    override fun getMinorVersion(): Int = 0
    override fun jdbcCompliant(): Boolean = false

    companion object {
        private const val URL_PREFIX = "jdbc:sqlite:"
    }
}
