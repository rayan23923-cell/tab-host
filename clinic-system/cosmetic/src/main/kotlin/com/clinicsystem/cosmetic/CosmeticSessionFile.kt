package com.clinicsystem.cosmetic

/**
 * Metadata for one uploaded before/after photo of a cosmetic session. The actual bytes live on
 * disk under [storagePath] (relative to [com.clinicsystem.core.config.AppConfig.uploadsPath]) —
 * see [CosmeticSessionFileStorage] — this row is only the catalog entry the API reads/writes,
 * same split as `patients.PatientFile`/`PatientFileStorage`.
 *
 * [kind] is `"before"` or `"after"`, matching the Flutter client's own `beforeImagePaths` vs
 * `afterImagePaths` split on `CosmeticSession`/`CosmeticVisit` — both are stored here under the
 * owning session's id, since only the session (not a nested visit) has a server-recognized id.
 */
data class CosmeticSessionFile(
    val id: String,
    val clinicId: String,
    val sessionId: String,
    val kind: String,
    val originalFileName: String,
    val contentType: String,
    val sizeBytes: Long,
    val storagePath: String,
    val createdAt: String,
)
