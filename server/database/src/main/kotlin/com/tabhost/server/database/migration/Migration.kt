package com.tabhost.server.database.migration

/** One versioned, ordered schema change. [version] must be unique and is never reused. */
data class Migration(
    val version: Int,
    val name: String,
    val sql: String,
)
