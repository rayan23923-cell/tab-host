package com.clinichost.app.jdbc

import android.database.Cursor
import java.sql.ResultSetMetaData
import java.sql.SQLException
import java.sql.Types

class AndroidSqliteResultSetMetaData(private val cursor: Cursor) : ResultSetMetaData {
    override fun getColumnCount(): Int = cursor.columnCount
    override fun getColumnLabel(column: Int): String = cursor.getColumnName(column - 1)
    override fun getColumnName(column: Int): String = cursor.getColumnName(column - 1)

    override fun getColumnType(column: Int): Int = when (cursor.getType(column - 1)) {
        Cursor.FIELD_TYPE_INTEGER -> Types.BIGINT
        Cursor.FIELD_TYPE_FLOAT -> Types.DOUBLE
        Cursor.FIELD_TYPE_BLOB -> Types.BLOB
        Cursor.FIELD_TYPE_NULL -> Types.NULL
        else -> Types.VARCHAR
    }

    override fun getColumnTypeName(column: Int): String = when (cursor.getType(column - 1)) {
        Cursor.FIELD_TYPE_INTEGER -> "INTEGER"
        Cursor.FIELD_TYPE_FLOAT -> "REAL"
        Cursor.FIELD_TYPE_BLOB -> "BLOB"
        Cursor.FIELD_TYPE_NULL -> "NULL"
        else -> "TEXT"
    }

    override fun getColumnClassName(column: Int): String = when (cursor.getType(column - 1)) {
        Cursor.FIELD_TYPE_INTEGER -> Long::class.javaObjectType.name
        Cursor.FIELD_TYPE_FLOAT -> Double::class.javaObjectType.name
        Cursor.FIELD_TYPE_BLOB -> ByteArray::class.java.name
        else -> String::class.java.name
    }

    override fun isNullable(column: Int): Int = ResultSetMetaData.columnNullableUnknown
    override fun isAutoIncrement(column: Int): Boolean = false
    override fun isCaseSensitive(column: Int): Boolean = true
    override fun isSearchable(column: Int): Boolean = true
    override fun isCurrency(column: Int): Boolean = false
    override fun isSigned(column: Int): Boolean = true
    override fun getColumnDisplaySize(column: Int): Int = 0
    override fun getPrecision(column: Int): Int = 0
    override fun getScale(column: Int): Int = 0
    override fun getTableName(column: Int): String = ""
    override fun getSchemaName(column: Int): String = ""
    override fun getCatalogName(column: Int): String = ""
    override fun isReadOnly(column: Int): Boolean = true
    override fun isWritable(column: Int): Boolean = false
    override fun isDefinitelyWritable(column: Int): Boolean = false

    override fun isWrapperFor(iface: Class<*>?): Boolean = iface?.isInstance(this) == true
    override fun <T : Any?> unwrap(iface: Class<T>?): T {
        if (iface != null && iface.isInstance(this)) @Suppress("UNCHECKED_CAST") return this as T
        throw SQLException("Not a wrapper for $iface")
    }
}
