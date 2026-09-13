package com.clinicsystem.cosmetic

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

private val VALID_KINDS = setOf("before", "after")

class CosmeticSessionFileService(
    private val files: CosmeticSessionFileRepository,
    private val storage: CosmeticSessionFileStorage,
) {
    suspend fun uploadFile(
        clinicId: String,
        sessionId: String,
        kind: String,
        originalFileName: String,
        contentType: String,
        bytes: ByteArray,
    ): CosmeticSessionFile {
        if (kind !in VALID_KINDS) {
            throw AppException.Validation(code = "INVALID_FILE_KIND", message = "kind must be one of ${VALID_KINDS.joinToString()}")
        }
        val id = Ids.newId()
        val storagePath = storage.write(clinicId, id, bytes)
        val file = CosmeticSessionFile(
            id = id,
            clinicId = clinicId,
            sessionId = sessionId,
            kind = kind,
            originalFileName = originalFileName,
            contentType = contentType,
            sizeBytes = bytes.size.toLong(),
            storagePath = storagePath,
            createdAt = Instant.now().toString(),
        )
        files.insert(file)
        return file
    }

    suspend fun getFile(id: String): CosmeticSessionFile = files.findById(id)
        ?: throw AppException.NotFound(code = "COSMETIC_SESSION_FILE_NOT_FOUND", message = "Cosmetic session file not found")

    suspend fun listFiles(sessionId: String): List<CosmeticSessionFile> = files.listForSession(sessionId)

    fun readBytes(file: CosmeticSessionFile): java.io.File = storage.read(file.storagePath)

    suspend fun deleteFile(id: String) {
        val file = getFile(id)
        files.delete(id)
        storage.delete(file.storagePath)
    }
}
