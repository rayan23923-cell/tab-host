package com.clinicsystem.patients

import java.io.File

/**
 * Writes/reads/deletes the actual file bytes on local disk, under [root] (see
 * [com.clinicsystem.core.config.AppConfig.uploadsPath]). Deliberately not object storage or a
 * DB blob column — a plain directory tree is enough for a single-clinic-server deployment and
 * needs no extra infrastructure; [com.clinicsystem.database.StorageHealth] already monitors the
 * disk this lives on.
 *
 * Layout: `<root>/<clinicId>/<fileId>`. [PatientFile.storagePath] stores that relative path
 * (`<clinicId>/<fileId>`) rather than an absolute one, so the root can move between deployments
 * without invalidating every existing row.
 */
class PatientFileStorage(private val root: File) {
    fun write(clinicId: String, fileId: String, bytes: ByteArray): String {
        val clinicDir = File(root, clinicId)
        clinicDir.mkdirs()
        val file = File(clinicDir, fileId)
        file.writeBytes(bytes)
        return "$clinicId/$fileId"
    }

    fun read(storagePath: String): File = File(root, storagePath)

    fun delete(storagePath: String) {
        File(root, storagePath).delete()
    }
}
