package com.clinicsystem.prescriptions

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

/**
 * Prescription CRUD, scoped to one clinic at a time. Framework-agnostic on purpose — `:api`
 * translates HTTP into these calls. Mirrors `:patients`' `PatientService` shape.
 */
class PrescriptionService(private val prescriptions: PrescriptionRepository) {

    /**
     * @param id lets an offline-first client supply its own id (it already generated one
     * locally before ever syncing) instead of getting one assigned. Rejected with
     * [AppException.Conflict] if already in use.
     */
    suspend fun createPrescription(
        clinicId: String,
        patientId: String?,
        patientName: String,
        age: String,
        sex: String,
        notes: String,
        prefix: String,
        suffix: String,
        requestedByDoctorId: String?,
        requestedByDoctorName: String?,
        date: String,
        drugsJson: String,
        createdById: String?,
        id: String? = null,
    ): Prescription {
        if (id != null && prescriptions.findById(id) != null) {
            throw AppException.Conflict(code = "PRESCRIPTION_ID_TAKEN", message = "A prescription with this id already exists")
        }
        val now = Instant.now().toString()
        val prescription = Prescription(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            patientId = patientId,
            patientName = patientName,
            age = age,
            sex = sex,
            notes = notes,
            prefix = prefix,
            suffix = suffix,
            requestedByDoctorId = requestedByDoctorId,
            requestedByDoctorName = requestedByDoctorName,
            status = "pending",
            date = date,
            drugsJson = drugsJson,
            createdById = createdById,
            createdAt = now,
            updatedAt = now,
        )
        prescriptions.insert(prescription)
        return prescription
    }

    suspend fun getPrescription(id: String): Prescription = prescriptions.findById(id)
        ?: throw AppException.NotFound(code = "PRESCRIPTION_NOT_FOUND", message = "Prescription not found")

    suspend fun listPrescriptions(clinicId: String): List<Prescription> = prescriptions.listForClinic(clinicId)

    suspend fun updateStatus(id: String, status: String): Prescription {
        getPrescription(id) // 404s if missing before writing
        prescriptions.updateStatus(id, status, Instant.now().toString())
        return getPrescription(id)
    }

    suspend fun deletePrescription(id: String) {
        getPrescription(id) // 404s if missing
        prescriptions.delete(id)
    }
}
