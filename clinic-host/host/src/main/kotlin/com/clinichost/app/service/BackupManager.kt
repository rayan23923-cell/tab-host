package com.clinichost.app.service

import android.content.Context
import java.io.File
import java.io.FileInputStream
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.zip.ZipEntry
import java.util.zip.ZipInputStream
import java.util.zip.ZipOutputStream

/**
 * Zips the server's SQLite database (plus its `-wal`/`-shm` files, if WAL checkpointing hasn't
 * folded them back into the main file yet) and the uploads directory (patient photos/documents)
 * into one timestamped file, and can restore from one later.
 *
 * Deliberately requires the server to be stopped for both operations (enforced by the caller —
 * see the UI, which only enables these buttons then) rather than reaching for SQLite's online
 * backup API: with the server down there is no concurrent writer to race, so a plain file copy
 * is correct by construction instead of merely "probably fine in practice".
 *
 * Backups are written under [Context.getExternalFilesDir] — no runtime permission needed on
 * modern Android, and (unlike internal storage) visible to a file manager or over USB, so they
 * can be copied off this device. They are still deleted if the app itself is uninstalled; true
 * off-device (cloud) backup is a separate, larger feature this doesn't attempt.
 */
object BackupManager {

    private const val DB_NAME = "clinicsystem.db"
    private val DB_SIDECAR_SUFFIXES = listOf("", "-wal", "-shm")

    private fun backupsDir(context: Context): File =
        (context.getExternalFilesDir("backups") ?: File(context.filesDir, "backups")).apply { mkdirs() }

    fun listBackups(context: Context): List<File> =
        backupsDir(context).listFiles { f -> f.extension == "zip" }
            ?.sortedByDescending { it.lastModified() }
            ?: emptyList()

    fun backup(context: Context): Result<File> = runCatching {
        val timestamp = SimpleDateFormat("yyyy-MM-dd_HHmmss", Locale.US).format(Date())
        val target = File(backupsDir(context), "clinichost-backup-$timestamp.zip")

        ZipOutputStream(FileOutputStream(target)).use { zip ->
            for (suffix in DB_SIDECAR_SUFFIXES) {
                val file = File(context.filesDir, "$DB_NAME$suffix")
                if (file.exists()) addFileToZip(zip, file, file.name)
            }
            val uploadsDir = File(context.filesDir, "uploads")
            if (uploadsDir.exists()) {
                addDirectoryToZip(zip, uploadsDir, "uploads")
            }
        }
        target
    }

    /** Overwrites the current database and uploads with the backup's contents. */
    fun restore(context: Context, backupFile: File): Result<Unit> = runCatching {
        for (suffix in DB_SIDECAR_SUFFIXES) {
            File(context.filesDir, "$DB_NAME$suffix").delete()
        }
        File(context.filesDir, "uploads").deleteRecursively()

        ZipInputStream(FileInputStream(backupFile)).use { zip ->
            var entry: ZipEntry? = zip.nextEntry
            while (entry != null) {
                val outFile = File(context.filesDir, entry.name)
                if (entry.isDirectory) {
                    outFile.mkdirs()
                } else {
                    outFile.parentFile?.mkdirs()
                    FileOutputStream(outFile).use { out -> zip.copyTo(out) }
                }
                zip.closeEntry()
                entry = zip.nextEntry
            }
        }
    }

    fun delete(backupFile: File): Boolean = backupFile.delete()

    /** Deletes all but the [keep] most recent backups — called after each automatic backup
     * (see [BackupWorker]) so unattended nightly runs don't grow storage use unbounded. Manual
     * backups from the UI are left alone by every other caller; the user prunes those by hand
     * via the existing "Delete" button. */
    fun pruneOldBackups(context: Context, keep: Int) {
        listBackups(context).drop(keep).forEach { it.delete() }
    }

    private fun addFileToZip(zip: ZipOutputStream, file: File, entryName: String) {
        zip.putNextEntry(ZipEntry(entryName))
        FileInputStream(file).use { it.copyTo(zip) }
        zip.closeEntry()
    }

    private fun addDirectoryToZip(zip: ZipOutputStream, dir: File, entryPrefix: String) {
        val children = dir.listFiles() ?: return
        for (child in children) {
            val entryName = "$entryPrefix/${child.name}"
            if (child.isDirectory) {
                addDirectoryToZip(zip, child, entryName)
            } else {
                addFileToZip(zip, child, entryName)
            }
        }
    }
}
