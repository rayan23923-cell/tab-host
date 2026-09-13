package com.clinicsystem.pharmacy

import java.io.File

/**
 * Writes/reads/deletes a pharmacy drug's photo on local disk, under [root] (same
 * `AppConfig.uploadsPath` root every other upload feature in this server uses). A drug has at
 * most one image at a time, so this is a deterministic path keyed by drug id — a re-upload
 * simply overwrites the previous file — same reasoning as `UserProfileImageStorage`.
 *
 * Layout: `<root>/pharmacy-drug-images/<clinicId>/<drugId>` — namespaced so it can never collide
 * with a patient file's or a profile image's path in the same root.
 */
class PharmacyDrugImageStorage(private val root: File) {
    fun write(clinicId: String, drugId: String, bytes: ByteArray): String {
        val clinicDir = File(File(root, "pharmacy-drug-images"), clinicId)
        clinicDir.mkdirs()
        val file = File(clinicDir, drugId)
        file.writeBytes(bytes)
        return "pharmacy-drug-images/$clinicId/$drugId"
    }

    fun read(storagePath: String): File = File(root, storagePath)

    fun delete(storagePath: String) {
        File(root, storagePath).delete()
    }
}
