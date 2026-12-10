package com.clinichost.app.jdbc

import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteStatement

/** Bind values a [PreparedStatement][java.sql.PreparedStatement] collected before execution. */
sealed class BoundValue {
    data class Str(val value: String) : BoundValue()
    data class Lng(val value: Long) : BoundValue()
    data class Dbl(val value: Double) : BoundValue()
    data class Bytes(val value: ByteArray) : BoundValue()
    object Null : BoundValue()
}

object AndroidSqliteJdbcUtil {

    /** True for statements that return rows and must go through `rawQuery`, not `execSQL`. */
    fun looksLikeQuery(sql: String): Boolean {
        val firstWord = sql.trim().takeWhile { !it.isWhitespace() }.uppercase()
        return firstWord == "SELECT" || firstWord == "PRAGMA" || firstWord == "WITH" || firstWord == "EXPLAIN"
    }

    private fun bind(statement: SQLiteStatement, values: List<BoundValue>) {
        values.forEachIndexed { index, value ->
            val position = index + 1
            when (value) {
                is BoundValue.Str -> statement.bindString(position, value.value)
                is BoundValue.Lng -> statement.bindLong(position, value.value)
                is BoundValue.Dbl -> statement.bindDouble(position, value.value)
                is BoundValue.Bytes -> statement.bindBlob(position, value.value)
                BoundValue.Null -> statement.bindNull(position)
            }
        }
    }

    /** Executes an INSERT/UPDATE/DELETE/DDL statement, returning the JDBC-style affected-row count. */
    fun executeWrite(db: SQLiteDatabase, sql: String, values: List<BoundValue>): Int {
        val firstWord = sql.trim().takeWhile { !it.isWhitespace() }.uppercase()
        val compiled = db.compileStatement(sql)
        return try {
            bind(compiled, values)
            when (firstWord) {
                "INSERT", "REPLACE" -> if (compiled.executeInsert() != -1L) 1 else 0
                "UPDATE", "DELETE" -> compiled.executeUpdateDelete()
                else -> {
                    compiled.execute()
                    0
                }
            }
        } finally {
            compiled.close()
        }
    }

    /** Runs a SELECT-shaped statement with bound values, converting them to `rawQuery`'s string args. */
    fun executeRead(db: SQLiteDatabase, sql: String, values: List<BoundValue>): android.database.Cursor {
        val args = values.map { value ->
            when (value) {
                is BoundValue.Str -> value.value
                is BoundValue.Lng -> value.value.toString()
                is BoundValue.Dbl -> value.value.toString()
                is BoundValue.Bytes -> throw UnsupportedOperationException(
                    "Binary parameters in SELECT statements are not supported by this JDBC bridge",
                )
                BoundValue.Null -> null
            }
        }
        return db.rawQuery(sql, args.toTypedArray())
    }
}
