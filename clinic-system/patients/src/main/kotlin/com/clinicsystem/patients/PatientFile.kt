package com.clinicsystem.patients

/**
 * Metadata for one uploaded patient photo or radiograph. The actual bytes live on disk under
 * [storagePath] (relative to [com.clinicsystem.core.config.AppConfig.uploadsPath]) — see
 * [PatientFileStorage] — this row is only the catalog entry the API reads/writes.
 *
 * [kind] is `"photo"` or `"radiograph"`, matching the Flutter client's own `imagePaths` vs
 * `radiographPaths` split on `Patient`.
 */
data class PatientFile(
    val id: String,
    val clinicId: String,
    val patientId: String,
    val kind: String,
    val originalFileName: String,
    val contentType: String,
    val sizeBytes: Long,
    val storagePath: String,
    val createdAt: String,
)
