package com.clinicsystem.patients

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

/** `model3d` = an STL scan (intraoral scanner / lab), stored like any other patient file. */
private val VALID_KINDS = setOf("photo", "radiograph", "model3d")

class PatientFileService(private val files: PatientFileRepository, private val storage: PatientFileStorage) {
    suspend fun uploadFile(
        clinicId: String,
        patientId: String,
        kind: String,
        originalFileName: String,
        contentType: String,
        bytes: ByteArray,
    ): PatientFile {
        if (kind !in VALID_KINDS) {
            throw AppException.Validation(code = "INVALID_FILE_KIND", message = "kind must be one of ${VALID_KINDS.joinToString()}")
        }
        val id = Ids.newId()
        val storagePath = storage.write(clinicId, id, bytes)
        val file = PatientFile(
            id = id,
            clinicId = clinicId,
            patientId = patientId,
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

    suspend fun getFile(id: String): PatientFile = files.findById(id)
        ?: throw AppException.NotFound(code = "PATIENT_FILE_NOT_FOUND", message = "Patient file not found")

    suspend fun listFiles(patientId: String): List<PatientFile> = files.listForPatient(patientId)

    fun readBytes(file: PatientFile): java.io.File = storage.read(file.storagePath)

    suspend fun deleteFile(id: String) {
        val file = getFile(id)
        files.delete(id)
        storage.delete(file.storagePath)
    }
}
