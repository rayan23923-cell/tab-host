package com.clinichost.app.jdbc

import android.database.Cursor
import java.io.InputStream
import java.io.Reader
import java.math.BigDecimal
import java.net.URL
import java.sql.Array as SqlArray
import java.sql.Blob
import java.sql.Clob
import java.sql.Date
import java.sql.NClob
import java.sql.Ref
import java.sql.ResultSet
import java.sql.ResultSetMetaData
import java.sql.RowId
import java.sql.SQLException
import java.sql.SQLFeatureNotSupportedException
import java.sql.SQLWarning
import java.sql.SQLXML
import java.sql.Statement
import java.sql.Time
import java.sql.Timestamp
import java.util.Calendar

/**
 * Wraps an Android [Cursor] (0-based columns, string/blob/long/double typed) as a JDBC
 * [ResultSet] (1-based columns). Only the surface Exposed 1.5.0's JDBC transaction manager and
 * repository code actually exercises is implemented — everything else throws
 * [SQLFeatureNotSupportedException] so a genuinely-missing call fails loudly and traceably
 * instead of silently misbehaving.
 */
class AndroidSqliteResultSet(private val cursor: Cursor) : ResultSet {

    private var closed = false
    private var lastWasNull = false
    // JDBC ResultSets start "before the first row"; a Cursor starts at position -1 too, so no
    // extra bookkeeping is needed for the initial state.

    private fun col(columnIndex: Int) = columnIndex - 1
    private fun col(columnLabel: String): Int {
        val index = cursor.getColumnIndex(columnLabel)
        if (index < 0) throw SQLException("No such column: $columnLabel")
        return index
    }

    private fun <T> nullable(columnIndex: Int, value: T?): T? {
        lastWasNull = value == null
        return value
    }

    override fun next(): Boolean = cursor.moveToNext()
    override fun close() {
        if (!closed) {
            closed = true
            cursor.close()
        }
    }
    override fun isClosed(): Boolean = closed || cursor.isClosed
    override fun wasNull(): Boolean = lastWasNull

    override fun getString(columnIndex: Int): String? =
        nullable(columnIndex, if (cursor.isNull(col(columnIndex))) null else cursor.getString(col(columnIndex)))
    override fun getString(columnLabel: String): String? = getString(col(columnLabel) + 1)

    override fun getBoolean(columnIndex: Int): Boolean = getLong(columnIndex) != 0L
    override fun getBoolean(columnLabel: String): Boolean = getBoolean(col(columnLabel) + 1)

    override fun getByte(columnIndex: Int): Byte = getLong(columnIndex).toByte()
    override fun getByte(columnLabel: String): Byte = getByte(col(columnLabel) + 1)

    override fun getShort(columnIndex: Int): Short = getLong(columnIndex).toShort()
    override fun getShort(columnLabel: String): Short = getShort(col(columnLabel) + 1)

    override fun getInt(columnIndex: Int): Int {
        val i = col(columnIndex)
        val isNull = cursor.isNull(i)
        lastWasNull = isNull
        return if (isNull) 0 else cursor.getInt(i)
    }
    override fun getInt(columnLabel: String): Int = getInt(col(columnLabel) + 1)

    override fun getLong(columnIndex: Int): Long {
        val i = col(columnIndex)
        val isNull = cursor.isNull(i)
        lastWasNull = isNull
        return if (isNull) 0L else cursor.getLong(i)
    }
    override fun getLong(columnLabel: String): Long = getLong(col(columnLabel) + 1)

    override fun getFloat(columnIndex: Int): Float = getDouble(columnIndex).toFloat()
    override fun getFloat(columnLabel: String): Float = getFloat(col(columnLabel) + 1)

    override fun getDouble(columnIndex: Int): Double {
        val i = col(columnIndex)
        val isNull = cursor.isNull(i)
        lastWasNull = isNull
        return if (isNull) 0.0 else cursor.getDouble(i)
    }
    override fun getDouble(columnLabel: String): Double = getDouble(col(columnLabel) + 1)

    override fun getBigDecimal(columnIndex: Int, scale: Int): BigDecimal? = getBigDecimal(columnIndex)
    override fun getBigDecimal(columnLabel: String, scale: Int): BigDecimal? = getBigDecimal(columnLabel)
    override fun getBigDecimal(columnIndex: Int): BigDecimal? =
        getString(columnIndex)?.let { BigDecimal(it) }
    override fun getBigDecimal(columnLabel: String): BigDecimal? = getBigDecimal(col(columnLabel) + 1)

    override fun getBytes(columnIndex: Int): ByteArray? =
        nullable(columnIndex, if (cursor.isNull(col(columnIndex))) null else cursor.getBlob(col(columnIndex)))
    override fun getBytes(columnLabel: String): ByteArray? = getBytes(col(columnLabel) + 1)

    override fun getObject(columnIndex: Int): Any? {
        val i = col(columnIndex)
        if (cursor.isNull(i)) {
            lastWasNull = true
            return null
        }
        lastWasNull = false
        return when (cursor.getType(i)) {
            Cursor.FIELD_TYPE_INTEGER -> cursor.getLong(i)
            Cursor.FIELD_TYPE_FLOAT -> cursor.getDouble(i)
            Cursor.FIELD_TYPE_BLOB -> cursor.getBlob(i)
            else -> cursor.getString(i)
        }
    }
    override fun getObject(columnLabel: String): Any? = getObject(col(columnLabel) + 1)
    override fun getObject(columnIndex: Int, map: MutableMap<String, Class<*>>?): Any? = getObject(columnIndex)
    override fun getObject(columnLabel: String, map: MutableMap<String, Class<*>>?): Any? = getObject(columnLabel)

    override fun findColumn(columnLabel: String): Int = col(columnLabel) + 1

    override fun getMetaData(): ResultSetMetaData = AndroidSqliteResultSetMetaData(cursor)

    override fun getRow(): Int = cursor.position + 1
    override fun isBeforeFirst(): Boolean = cursor.isBeforeFirst
    override fun isAfterLast(): Boolean = cursor.isAfterLast
    override fun isFirst(): Boolean = cursor.isFirst
    override fun isLast(): Boolean = cursor.isLast
    override fun first(): Boolean = cursor.moveToFirst()
    override fun last(): Boolean = cursor.moveToLast()
    override fun beforeFirst() { cursor.moveToPosition(-1) }
    override fun afterLast() { cursor.moveToPosition(cursor.count) }
    override fun absolute(row: Int): Boolean = cursor.moveToPosition(if (row >= 0) row - 1 else cursor.count + row)
    override fun relative(rows: Int): Boolean = cursor.move(rows)
    override fun previous(): Boolean = cursor.moveToPrevious()

    override fun getFetchDirection(): Int = ResultSet.FETCH_FORWARD
    override fun setFetchDirection(direction: Int) {}
    override fun getFetchSize(): Int = 0
    override fun setFetchSize(rows: Int) {}
    override fun getType(): Int = ResultSet.TYPE_FORWARD_ONLY
    override fun getConcurrency(): Int = ResultSet.CONCUR_READ_ONLY
    override fun getHoldability(): Int = ResultSet.HOLD_CURSORS_OVER_COMMIT

    override fun getWarnings(): SQLWarning? = null
    override fun clearWarnings() {}
    override fun getCursorName(): String = throw SQLFeatureNotSupportedException()
    override fun getStatement(): Statement? = null

    override fun rowUpdated(): Boolean = false
    override fun rowInserted(): Boolean = false
    override fun rowDeleted(): Boolean = false

    override fun isWrapperFor(iface: Class<*>?): Boolean = iface?.isInstance(this) == true
    override fun <T : Any?> unwrap(iface: Class<T>?): T {
        if (iface != null && iface.isInstance(this)) @Suppress("UNCHECKED_CAST") return this as T
        throw SQLException("Not a wrapper for $iface")
    }

    // --- Streaming / update / advanced types: not used by Exposed's SQLite dialect here ---
    override fun getAsciiStream(columnIndex: Int): InputStream = throw SQLFeatureNotSupportedException()
    override fun getAsciiStream(columnLabel: String): InputStream = throw SQLFeatureNotSupportedException()
    override fun getUnicodeStream(columnIndex: Int): InputStream = throw SQLFeatureNotSupportedException()
    override fun getUnicodeStream(columnLabel: String): InputStream = throw SQLFeatureNotSupportedException()
    override fun getBinaryStream(columnIndex: Int): InputStream = throw SQLFeatureNotSupportedException()
    override fun getBinaryStream(columnLabel: String): InputStream = throw SQLFeatureNotSupportedException()
    override fun getCharacterStream(columnIndex: Int): Reader = throw SQLFeatureNotSupportedException()
    override fun getCharacterStream(columnLabel: String): Reader = throw SQLFeatureNotSupportedException()
    override fun getNCharacterStream(columnIndex: Int): Reader = throw SQLFeatureNotSupportedException()
    override fun getNCharacterStream(columnLabel: String): Reader = throw SQLFeatureNotSupportedException()
    override fun getNString(columnIndex: Int): String? = getString(columnIndex)
    override fun getNString(columnLabel: String): String? = getString(columnLabel)
    override fun getDate(columnIndex: Int): Date = throw SQLFeatureNotSupportedException()
    override fun getDate(columnLabel: String): Date = throw SQLFeatureNotSupportedException()
    override fun getDate(columnIndex: Int, cal: Calendar?): Date = throw SQLFeatureNotSupportedException()
    override fun getDate(columnLabel: String, cal: Calendar?): Date = throw SQLFeatureNotSupportedException()
    override fun getTime(columnIndex: Int): Time = throw SQLFeatureNotSupportedException()
    override fun getTime(columnLabel: String): Time = throw SQLFeatureNotSupportedException()
    override fun getTime(columnIndex: Int, cal: Calendar?): Time = throw SQLFeatureNotSupportedException()
    override fun getTime(columnLabel: String, cal: Calendar?): Time = throw SQLFeatureNotSupportedException()
    override fun getTimestamp(columnIndex: Int): Timestamp = throw SQLFeatureNotSupportedException()
    override fun getTimestamp(columnLabel: String): Timestamp = throw SQLFeatureNotSupportedException()
    override fun getTimestamp(columnIndex: Int, cal: Calendar?): Timestamp = throw SQLFeatureNotSupportedException()
    override fun getTimestamp(columnLabel: String, cal: Calendar?): Timestamp = throw SQLFeatureNotSupportedException()
    override fun getURL(columnIndex: Int): URL = throw SQLFeatureNotSupportedException()
    override fun getURL(columnLabel: String): URL = throw SQLFeatureNotSupportedException()
    override fun getRef(columnIndex: Int): Ref = throw SQLFeatureNotSupportedException()
    override fun getRef(columnLabel: String): Ref = throw SQLFeatureNotSupportedException()
    override fun getBlob(columnIndex: Int): Blob = throw SQLFeatureNotSupportedException()
    override fun getBlob(columnLabel: String): Blob = throw SQLFeatureNotSupportedException()
    override fun getClob(columnIndex: Int): Clob = throw SQLFeatureNotSupportedException()
    override fun getClob(columnLabel: String): Clob = throw SQLFeatureNotSupportedException()
    override fun getNClob(columnIndex: Int): NClob = throw SQLFeatureNotSupportedException()
    override fun getNClob(columnLabel: String): NClob = throw SQLFeatureNotSupportedException()
    override fun getArray(columnIndex: Int): SqlArray = throw SQLFeatureNotSupportedException()
    override fun getArray(columnLabel: String): SqlArray = throw SQLFeatureNotSupportedException()
    override fun getRowId(columnIndex: Int): RowId = throw SQLFeatureNotSupportedException()
    override fun getRowId(columnLabel: String): RowId = throw SQLFeatureNotSupportedException()
    override fun getSQLXML(columnIndex: Int): SQLXML = throw SQLFeatureNotSupportedException()
    override fun getSQLXML(columnLabel: String): SQLXML = throw SQLFeatureNotSupportedException()

    override fun refreshRow(): Unit = throw SQLFeatureNotSupportedException()
    override fun cancelRowUpdates(): Unit = throw SQLFeatureNotSupportedException()
    override fun moveToInsertRow(): Unit = throw SQLFeatureNotSupportedException()
    override fun moveToCurrentRow(): Unit = throw SQLFeatureNotSupportedException()
    override fun insertRow(): Unit = throw SQLFeatureNotSupportedException()
    override fun updateRow(): Unit = throw SQLFeatureNotSupportedException()
    override fun deleteRow(): Unit = throw SQLFeatureNotSupportedException()

    private fun unsupportedUpdate(): Nothing = throw SQLFeatureNotSupportedException("ResultSet is read-only")
    override fun updateNull(columnIndex: Int) = unsupportedUpdate()
    override fun updateNull(columnLabel: String) = unsupportedUpdate()
    override fun updateBoolean(columnIndex: Int, x: Boolean) = unsupportedUpdate()
    override fun updateBoolean(columnLabel: String, x: Boolean) = unsupportedUpdate()
    override fun updateByte(columnIndex: Int, x: Byte) = unsupportedUpdate()
    override fun updateByte(columnLabel: String, x: Byte) = unsupportedUpdate()
    override fun updateShort(columnIndex: Int, x: Short) = unsupportedUpdate()
    override fun updateShort(columnLabel: String, x: Short) = unsupportedUpdate()
    override fun updateInt(columnIndex: Int, x: Int) = unsupportedUpdate()
    override fun updateInt(columnLabel: String, x: Int) = unsupportedUpdate()
    override fun updateLong(columnIndex: Int, x: Long) = unsupportedUpdate()
    override fun updateLong(columnLabel: String, x: Long) = unsupportedUpdate()
    override fun updateFloat(columnIndex: Int, x: Float) = unsupportedUpdate()
    override fun updateFloat(columnLabel: String, x: Float) = unsupportedUpdate()
    override fun updateDouble(columnIndex: Int, x: Double) = unsupportedUpdate()
    override fun updateDouble(columnLabel: String, x: Double) = unsupportedUpdate()
    override fun updateBigDecimal(columnIndex: Int, x: BigDecimal?) = unsupportedUpdate()
    override fun updateBigDecimal(columnLabel: String, x: BigDecimal?) = unsupportedUpdate()
    override fun updateString(columnIndex: Int, x: String?) = unsupportedUpdate()
    override fun updateString(columnLabel: String, x: String?) = unsupportedUpdate()
    override fun updateNString(columnIndex: Int, nString: String?) = unsupportedUpdate()
    override fun updateNString(columnLabel: String, nString: String?) = unsupportedUpdate()
    override fun updateBytes(columnIndex: Int, x: ByteArray?) = unsupportedUpdate()
    override fun updateBytes(columnLabel: String, x: ByteArray?) = unsupportedUpdate()
    override fun updateDate(columnIndex: Int, x: Date?) = unsupportedUpdate()
    override fun updateDate(columnLabel: String, x: Date?) = unsupportedUpdate()
    override fun updateTime(columnIndex: Int, x: Time?) = unsupportedUpdate()
    override fun updateTime(columnLabel: String, x: Time?) = unsupportedUpdate()
    override fun updateTimestamp(columnIndex: Int, x: Timestamp?) = unsupportedUpdate()
    override fun updateTimestamp(columnLabel: String, x: Timestamp?) = unsupportedUpdate()
    override fun updateAsciiStream(columnIndex: Int, x: InputStream?, length: Int) = unsupportedUpdate()
    override fun updateAsciiStream(columnLabel: String, x: InputStream?, length: Int) = unsupportedUpdate()
    override fun updateAsciiStream(columnIndex: Int, x: InputStream?) = unsupportedUpdate()
    override fun updateAsciiStream(columnLabel: String, x: InputStream?) = unsupportedUpdate()
    override fun updateAsciiStream(columnIndex: Int, x: InputStream?, length: Long) = unsupportedUpdate()
    override fun updateAsciiStream(columnLabel: String, x: InputStream?, length: Long) = unsupportedUpdate()
    override fun updateBinaryStream(columnIndex: Int, x: InputStream?, length: Int) = unsupportedUpdate()
    override fun updateBinaryStream(columnLabel: String, x: InputStream?, length: Int) = unsupportedUpdate()
    override fun updateBinaryStream(columnIndex: Int, x: InputStream?) = unsupportedUpdate()
    override fun updateBinaryStream(columnLabel: String, x: InputStream?) = unsupportedUpdate()
    override fun updateBinaryStream(columnIndex: Int, x: InputStream?, length: Long) = unsupportedUpdate()
    override fun updateBinaryStream(columnLabel: String, x: InputStream?, length: Long) = unsupportedUpdate()
    override fun updateCharacterStream(columnIndex: Int, x: Reader?, length: Int) = unsupportedUpdate()
    override fun updateCharacterStream(columnLabel: String, reader: Reader?, length: Int) = unsupportedUpdate()
    override fun updateCharacterStream(columnIndex: Int, x: Reader?) = unsupportedUpdate()
    override fun updateCharacterStream(columnLabel: String, reader: Reader?) = unsupportedUpdate()
    override fun updateCharacterStream(columnIndex: Int, x: Reader?, length: Long) = unsupportedUpdate()
    override fun updateCharacterStream(columnLabel: String, reader: Reader?, length: Long) = unsupportedUpdate()
    override fun updateNCharacterStream(columnIndex: Int, x: Reader?) = unsupportedUpdate()
    override fun updateNCharacterStream(columnLabel: String, reader: Reader?) = unsupportedUpdate()
    override fun updateNCharacterStream(columnIndex: Int, x: Reader?, length: Long) = unsupportedUpdate()
    override fun updateNCharacterStream(columnLabel: String, reader: Reader?, length: Long) = unsupportedUpdate()
    override fun updateObject(columnIndex: Int, x: Any?, scaleOrLength: Int) = unsupportedUpdate()
    override fun updateObject(columnLabel: String, x: Any?, scaleOrLength: Int) = unsupportedUpdate()
    override fun updateObject(columnIndex: Int, x: Any?) = unsupportedUpdate()
    override fun updateObject(columnLabel: String, x: Any?) = unsupportedUpdate()
    override fun updateRef(columnIndex: Int, x: Ref?) = unsupportedUpdate()
    override fun updateRef(columnLabel: String, x: Ref?) = unsupportedUpdate()
    override fun updateBlob(columnIndex: Int, x: Blob?) = unsupportedUpdate()
    override fun updateBlob(columnLabel: String, x: Blob?) = unsupportedUpdate()
    override fun updateBlob(columnIndex: Int, inputStream: InputStream?, length: Long) = unsupportedUpdate()
    override fun updateBlob(columnLabel: String, inputStream: InputStream?, length: Long) = unsupportedUpdate()
    override fun updateBlob(columnIndex: Int, inputStream: InputStream?) = unsupportedUpdate()
    override fun updateBlob(columnLabel: String, inputStream: InputStream?) = unsupportedUpdate()
    override fun updateClob(columnIndex: Int, x: Clob?) = unsupportedUpdate()
    override fun updateClob(columnLabel: String, x: Clob?) = unsupportedUpdate()
    override fun updateClob(columnIndex: Int, reader: Reader?, length: Long) = unsupportedUpdate()
    override fun updateClob(columnLabel: String, reader: Reader?, length: Long) = unsupportedUpdate()
    override fun updateClob(columnIndex: Int, reader: Reader?) = unsupportedUpdate()
    override fun updateClob(columnLabel: String, reader: Reader?) = unsupportedUpdate()
    override fun updateNClob(columnIndex: Int, nClob: NClob?) = unsupportedUpdate()
    override fun updateNClob(columnLabel: String, nClob: NClob?) = unsupportedUpdate()
    override fun updateNClob(columnIndex: Int, reader: Reader?, length: Long) = unsupportedUpdate()
    override fun updateNClob(columnLabel: String, reader: Reader?, length: Long) = unsupportedUpdate()
    override fun updateNClob(columnIndex: Int, reader: Reader?) = unsupportedUpdate()
    override fun updateNClob(columnLabel: String, reader: Reader?) = unsupportedUpdate()
    override fun updateSQLXML(columnIndex: Int, xmlObject: SQLXML?) = unsupportedUpdate()
    override fun updateSQLXML(columnLabel: String, xmlObject: SQLXML?) = unsupportedUpdate()
    override fun updateArray(columnIndex: Int, x: SqlArray?) = unsupportedUpdate()
    override fun updateArray(columnLabel: String, x: SqlArray?) = unsupportedUpdate()
    override fun updateRowId(columnIndex: Int, x: RowId?) = unsupportedUpdate()
    override fun updateRowId(columnLabel: String, x: RowId?) = unsupportedUpdate()
}
