package com.clinichost.app.jdbc

import android.database.sqlite.SQLiteDatabase
import java.io.InputStream
import java.io.Reader
import java.math.BigDecimal
import java.net.URL
import java.sql.Array as SqlArray
import java.sql.Blob
import java.sql.Clob
import java.sql.Connection
import java.sql.Date
import java.sql.NClob
import java.sql.ParameterMetaData
import java.sql.Ref
import java.sql.ResultSet
import java.sql.ResultSetMetaData
import java.sql.RowId
import java.sql.SQLException
import java.sql.SQLFeatureNotSupportedException
import java.sql.SQLXML
import java.sql.PreparedStatement
import java.sql.Time
import java.sql.Timestamp
import java.util.Calendar

/**
 * A precompiled statement whose actual execution strategy (query via `rawQuery` vs write via
 * `compileStatement`) is decided per-call, matching how JDBC lets the same [PreparedStatement]
 * be run through [executeQuery], [executeUpdate], or [execute].
 */
class AndroidSqlitePreparedStatement(
    db: SQLiteDatabase,
    connection: Connection,
    private val sql: String,
) : AndroidSqliteStatement(db, connection), PreparedStatement {

    private val parameters = sortedMapOf<Int, BoundValue>()

    private fun boundValues(): List<BoundValue> {
        val count = if (parameters.isEmpty()) 0 else parameters.keys.max()
        return (1..count).map { parameters[it] ?: BoundValue.Null }
    }

    override fun executeQuery(): ResultSet =
        AndroidSqliteResultSet(AndroidSqliteJdbcUtil.executeRead(db, sql, boundValues()))

    override fun executeUpdate(): Int = AndroidSqliteJdbcUtil.executeWrite(db, sql, boundValues())

    override fun execute(): Boolean {
        return if (AndroidSqliteJdbcUtil.looksLikeQuery(sql)) {
            executeQuery()
            true
        } else {
            executeUpdate()
            false
        }
    }

    override fun clearParameters() { parameters.clear() }

    override fun setNull(parameterIndex: Int, sqlType: Int) { parameters[parameterIndex] = BoundValue.Null }
    override fun setNull(parameterIndex: Int, sqlType: Int, typeName: String?) { parameters[parameterIndex] = BoundValue.Null }
    override fun setBoolean(parameterIndex: Int, x: Boolean) { parameters[parameterIndex] = BoundValue.Lng(if (x) 1 else 0) }
    override fun setByte(parameterIndex: Int, x: Byte) { parameters[parameterIndex] = BoundValue.Lng(x.toLong()) }
    override fun setShort(parameterIndex: Int, x: Short) { parameters[parameterIndex] = BoundValue.Lng(x.toLong()) }
    override fun setInt(parameterIndex: Int, x: Int) { parameters[parameterIndex] = BoundValue.Lng(x.toLong()) }
    override fun setLong(parameterIndex: Int, x: Long) { parameters[parameterIndex] = BoundValue.Lng(x) }
    override fun setFloat(parameterIndex: Int, x: Float) { parameters[parameterIndex] = BoundValue.Dbl(x.toDouble()) }
    override fun setDouble(parameterIndex: Int, x: Double) { parameters[parameterIndex] = BoundValue.Dbl(x) }
    override fun setBigDecimal(parameterIndex: Int, x: BigDecimal?) {
        parameters[parameterIndex] = if (x == null) BoundValue.Null else BoundValue.Str(x.toPlainString())
    }
    override fun setString(parameterIndex: Int, x: String?) {
        parameters[parameterIndex] = if (x == null) BoundValue.Null else BoundValue.Str(x)
    }
    override fun setBytes(parameterIndex: Int, x: ByteArray?) {
        parameters[parameterIndex] = if (x == null) BoundValue.Null else BoundValue.Bytes(x)
    }
    override fun setObject(parameterIndex: Int, x: Any?) {
        parameters[parameterIndex] = when (x) {
            null -> BoundValue.Null
            is Boolean -> BoundValue.Lng(if (x) 1 else 0)
            is Byte -> BoundValue.Lng(x.toLong())
            is Short -> BoundValue.Lng(x.toLong())
            is Int -> BoundValue.Lng(x.toLong())
            is Long -> BoundValue.Lng(x)
            is Float -> BoundValue.Dbl(x.toDouble())
            is Double -> BoundValue.Dbl(x)
            is BigDecimal -> BoundValue.Str(x.toPlainString())
            is ByteArray -> BoundValue.Bytes(x)
            else -> BoundValue.Str(x.toString())
        }
    }
    override fun setObject(parameterIndex: Int, x: Any?, targetSqlType: Int) = setObject(parameterIndex, x)
    override fun setObject(parameterIndex: Int, x: Any?, targetSqlType: Int, scaleOrLength: Int) = setObject(parameterIndex, x)

    override fun getMetaData(): ResultSetMetaData = throw SQLFeatureNotSupportedException()
    override fun getParameterMetaData(): ParameterMetaData = throw SQLFeatureNotSupportedException()

    override fun addBatch() { throw SQLFeatureNotSupportedException() }

    // --- Streams / advanced JDBC types: not used against this schema ---
    override fun setAsciiStream(parameterIndex: Int, x: InputStream?, length: Int) = throw SQLFeatureNotSupportedException()
    override fun setAsciiStream(parameterIndex: Int, x: InputStream?, length: Long) = throw SQLFeatureNotSupportedException()
    override fun setAsciiStream(parameterIndex: Int, x: InputStream?) = throw SQLFeatureNotSupportedException()
    override fun setUnicodeStream(parameterIndex: Int, x: InputStream?, length: Int) = throw SQLFeatureNotSupportedException()
    override fun setBinaryStream(parameterIndex: Int, x: InputStream?, length: Int) = throw SQLFeatureNotSupportedException()
    override fun setBinaryStream(parameterIndex: Int, x: InputStream?, length: Long) = throw SQLFeatureNotSupportedException()
    override fun setBinaryStream(parameterIndex: Int, x: InputStream?) = throw SQLFeatureNotSupportedException()
    override fun setCharacterStream(parameterIndex: Int, reader: Reader?, length: Int) = throw SQLFeatureNotSupportedException()
    override fun setCharacterStream(parameterIndex: Int, reader: Reader?, length: Long) = throw SQLFeatureNotSupportedException()
    override fun setCharacterStream(parameterIndex: Int, reader: Reader?) = throw SQLFeatureNotSupportedException()
    override fun setNCharacterStream(parameterIndex: Int, value: Reader?) = throw SQLFeatureNotSupportedException()
    override fun setNCharacterStream(parameterIndex: Int, value: Reader?, length: Long) = throw SQLFeatureNotSupportedException()
    override fun setRef(parameterIndex: Int, x: Ref?) = throw SQLFeatureNotSupportedException()
    override fun setBlob(parameterIndex: Int, x: Blob?) = throw SQLFeatureNotSupportedException()
    override fun setBlob(parameterIndex: Int, inputStream: InputStream?, length: Long) = throw SQLFeatureNotSupportedException()
    override fun setBlob(parameterIndex: Int, inputStream: InputStream?) = throw SQLFeatureNotSupportedException()
    override fun setClob(parameterIndex: Int, x: Clob?) = throw SQLFeatureNotSupportedException()
    override fun setClob(parameterIndex: Int, reader: Reader?, length: Long) = throw SQLFeatureNotSupportedException()
    override fun setClob(parameterIndex: Int, reader: Reader?) = throw SQLFeatureNotSupportedException()
    override fun setNClob(parameterIndex: Int, value: NClob?) = throw SQLFeatureNotSupportedException()
    override fun setNClob(parameterIndex: Int, reader: Reader?, length: Long) = throw SQLFeatureNotSupportedException()
    override fun setNClob(parameterIndex: Int, reader: Reader?) = throw SQLFeatureNotSupportedException()
    override fun setArray(parameterIndex: Int, x: SqlArray?) = throw SQLFeatureNotSupportedException()
    override fun setURL(parameterIndex: Int, x: URL?) = throw SQLFeatureNotSupportedException()
    override fun setRowId(parameterIndex: Int, x: RowId?) = throw SQLFeatureNotSupportedException()
    override fun setNString(parameterIndex: Int, value: String?) = setString(parameterIndex, value)
    override fun setSQLXML(parameterIndex: Int, xmlObject: SQLXML?) = throw SQLFeatureNotSupportedException()
    override fun setDate(parameterIndex: Int, x: Date?) = throw SQLFeatureNotSupportedException()
    override fun setDate(parameterIndex: Int, x: Date?, cal: Calendar?) = throw SQLFeatureNotSupportedException()
    override fun setTime(parameterIndex: Int, x: Time?) = throw SQLFeatureNotSupportedException()
    override fun setTime(parameterIndex: Int, x: Time?, cal: Calendar?) = throw SQLFeatureNotSupportedException()
    override fun setTimestamp(parameterIndex: Int, x: Timestamp?) = throw SQLFeatureNotSupportedException()
    override fun setTimestamp(parameterIndex: Int, x: Timestamp?, cal: Calendar?) = throw SQLFeatureNotSupportedException()
}
