package com.clinicsystem.identity.user

import java.io.File

/**
 * Writes/reads/deletes a user's avatar on local disk, under [root] (same
 * `AppConfig.uploadsPath` root the patients module's `PatientFileStorage` uses). A user has at
 * most one profile image at a time, so unlike patient files this is a deterministic path keyed
 * by user id — a re-upload simply overwrites the previous file, no separate row/id bookkeeping
 * needed.
 *
 * Layout: `<root>/profile-images/<clinicId>/<userId>` — namespaced under `profile-images/` so it
 * can never collide with a patient file's `<clinicId>/<fileId>` path in the same root.
 */
class UserProfileImageStorage(private val root: File) {
    fun write(clinicId: String, userId: String, bytes: ByteArray): String {
        val clinicDir = File(File(root, "profile-images"), clinicId)
        clinicDir.mkdirs()
        val file = File(clinicDir, userId)
        file.writeBytes(bytes)
        return "profile-images/$clinicId/$userId"
    }

    fun read(storagePath: String): File = File(root, storagePath)

    fun delete(storagePath: String) {
        File(root, storagePath).delete()
    }
}
