package com.clinicsystem.cosmetic

import java.io.File

/**
 * Writes/reads/deletes the actual file bytes on local disk, under [root] (see
 * `AppConfig.uploadsPath`) — same layout convention as `patients.PatientFileStorage`.
 *
 * Layout: `<root>/cosmetic-session-files/<clinicId>/<fileId>`. [CosmeticSessionFile.storagePath]
 * stores that relative path, not an absolute one, so the root can move between deployments
 * without invalidating every existing row.
 */
class CosmeticSessionFileStorage(private val root: File) {
    fun write(clinicId: String, fileId: String, bytes: ByteArray): String {
        val clinicDir = File(File(root, "cosmetic-session-files"), clinicId)
        clinicDir.mkdirs()
        val file = File(clinicDir, fileId)
        file.writeBytes(bytes)
        return "cosmetic-session-files/$clinicId/$fileId"
    }

    fun read(storagePath: String): File = File(root, storagePath)

    fun delete(storagePath: String) {
        File(root, storagePath).delete()
    }
}
