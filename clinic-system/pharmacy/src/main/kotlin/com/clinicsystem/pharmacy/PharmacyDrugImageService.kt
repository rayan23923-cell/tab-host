package com.clinicsystem.pharmacy

import com.clinicsystem.core.error.AppException
import java.io.File

class PharmacyDrugImageService(
    private val drugs: PharmacyDrugRepository,
    private val storage: PharmacyDrugImageStorage,
) {
    suspend fun getDrug(id: String): PharmacyDrug = drugs.findById(id)
        ?: throw AppException.NotFound(code = "PHARMACY_DRUG_NOT_FOUND", message = "Pharmacy drug not found")

    suspend fun upload(drug: PharmacyDrug, contentType: String, bytes: ByteArray): PharmacyDrug {
        val storagePath = storage.write(drug.clinicId, drug.id, bytes)
        val updated = drug.copy(imagePath = storagePath, imageContentType = contentType)
        drugs.update(updated)
        return updated
    }

    fun readBytes(drug: PharmacyDrug): File {
        val storagePath = drug.imagePath
            ?: throw AppException.NotFound(code = "PHARMACY_DRUG_IMAGE_NOT_FOUND", message = "This drug has no image")
        return storage.read(storagePath)
    }

    suspend fun delete(drug: PharmacyDrug): PharmacyDrug {
        drug.imagePath?.let { storage.delete(it) }
        val updated = drug.copy(imagePath = null, imageContentType = null)
        drugs.update(updated)
        return updated
    }
}
