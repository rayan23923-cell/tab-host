package com.tabhost.server.database

import java.io.File

/**
 * Disk-space check for the partition holding the SQLite file. A full disk corrupts writes
 * silently on some filesystems, so this is meant to be checked well before that happens —
 * not just reported after the fact.
 */
object StorageHealth {
    enum class Level { OK, WARNING, CRITICAL_WARNING, CRITICAL }

    data class Status(
        val level: Level,
        val usedBytes: Long,
        val freeBytes: Long,
        val totalBytes: Long,
        val usedPercent: Int,
    )

    /** @param root any path on the filesystem to check; callers pass the database's directory. */
    fun check(root: File): Status {
        val total = root.totalSpace
        val free = root.usableSpace
        val used = total - free
        val usedPercent = if (total > 0) ((used * 100) / total).toInt() else 0

        return Status(classify(usedPercent), used, free, total, usedPercent)
    }

    fun classify(usedPercent: Int): Level = when {
        usedPercent >= 95 -> Level.CRITICAL
        usedPercent >= 85 -> Level.CRITICAL_WARNING
        usedPercent >= 70 -> Level.WARNING
        else -> Level.OK
    }
}
