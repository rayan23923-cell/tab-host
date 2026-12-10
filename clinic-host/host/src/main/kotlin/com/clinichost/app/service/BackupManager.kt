package com.clinichost.app.service

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.util.Log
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
        copyToPublicDocuments(context, target)
        target
    }

    /** Where the public copies go: Documents/AzoClinic on the phone's shared storage. */
    const val PUBLIC_FOLDER = "Documents/AzoClinic"

    /**
     * Copies a backup into the phone's shared Documents/AzoClinic folder. Unlike the app's own
     * folders, that one survives uninstalling or reinstalling the app, so the data can be
     * restored afterwards with "Restore from file". Best effort: a failure here never fails
     * the backup itself. Needs Android 10+ (no storage permission required there).
     */
    private fun copyToPublicDocuments(context: Context, file: File) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        runCatching {
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, file.name)
                put(MediaStore.MediaColumns.MIME_TYPE, "application/zip")
                put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOCUMENTS + "/AzoClinic")
            }
            val resolver = context.contentResolver
            val uri = resolver.insert(MediaStore.Files.getContentUri("external"), values) ?: error("MediaStore insert failed")
            resolver.openOutputStream(uri)?.use { out -> FileInputStream(file).use { it.copyTo(out) } }
            prunePublicCopies(context, keep = 14)
        }.onFailure { Log.w("BackupManager", "Couldn't copy backup to shared Documents", it) }
    }

    /** Deletes this install's older public copies beyond [keep]. Copies made by an earlier
     * install aren't visible to this one and are left for the user. */
    private fun prunePublicCopies(context: Context, keep: Int) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return
        val resolver = context.contentResolver
        val collection = MediaStore.Files.getContentUri("external")
        val uris = mutableListOf<Uri>()
        resolver.query(
            collection,
            arrayOf(MediaStore.MediaColumns._ID),
            "${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ? AND ${MediaStore.MediaColumns.DISPLAY_NAME} LIKE ?",
            arrayOf("%Documents/AzoClinic%", "clinichost-backup-%"),
            "${MediaStore.MediaColumns.DATE_ADDED} DESC",
        )?.use { c ->
            while (c.moveToNext()) uris += android.content.ContentUris.withAppendedId(collection, c.getLong(0))
        }
        uris.drop(keep).forEach { runCatching { resolver.delete(it, null, null) } }
    }

    /** Restores from a backup the user picked with the system file picker (e.g. a copy in
     * Documents/AzoClinic left from before a reinstall). */
    fun restoreFromUri(context: Context, uri: Uri): Result<Unit> = runCatching {
        val temp = File(context.cacheDir, "restore-${System.currentTimeMillis()}.zip")
        try {
            context.contentResolver.openInputStream(uri)?.use { input -> FileOutputStream(temp).use { input.copyTo(it) } }
                ?: error("Couldn't open the file")
            ZipInputStream(FileInputStream(temp)).use { zip ->
                var found = false
                var e = zip.nextEntry
                while (e != null) {
                    if (e.name == DB_NAME) found = true
                    e = zip.nextEntry
                }
                require(found) { "This file isn't a clinic backup" }
            }
            restore(context, temp).getOrThrow()
        } finally {
            temp.delete()
        }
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
                require(outFile.canonicalPath.startsWith(context.filesDir.canonicalPath + File.separator)) { "Bad entry in backup: ${entry.name}" }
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
