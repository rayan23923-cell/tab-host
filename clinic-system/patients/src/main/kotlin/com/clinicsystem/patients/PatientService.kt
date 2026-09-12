package com.clinicsystem.patients

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

/**
 * Patient CRUD, scoped to one clinic at a time. Framework-agnostic on purpose — `:api`
 * translates HTTP into these calls.
 */
class PatientService(private val patients: PatientRepository) {

    /**
     * @param id lets an offline-first client (e.g. one that already generated a UUID and
     * started using it locally before the record ever reaches the server) supply its own id
     * instead of getting one assigned — the same id must then work for every later update.
     * Rejected with [AppException.Conflict] if already in use.
     */
    suspend fun createPatient(
        clinicId: String,
        name: String,
        age: String,
        sex: String,
        createdById: String?,
        clinicalDataJson: String = "{}",
        id: String? = null,
    ): Patient {
        if (id != null && patients.findById(id) != null) {
            throw AppException.Conflict(code = "PATIENT_ID_TAKEN", message = "A patient with this id already exists")
        }
        val now = Instant.now().toString()
        val patient = Patient(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            name = name,
            age = age,
            sex = sex,
            phone = "",
            address = "",
            email = "",
            medicalHistory = "",
            allergies = "",
            currentMedications = "",
            chiefComplaint = "",
            diagnosis = "",
            additionalExamNotes = "",
            maritalStatus = "Single",
            isPregnant = false,
            occupation = "",
            referralDoctor = "",
            drugSensitivity = "",
            appointmentDoctor = "",
            appointmentDoctorId = null,
            appointmentStatus = "pending",
            appointmentNotes = "",
            appointmentRoom = null,
            isArchived = false,
            createdById = createdById,
            nextVisit = null,
            nextVisitEnd = null,
            clinicalDataJson = clinicalDataJson,
            createdAt = now,
            updatedAt = now,
        )
        patients.insert(patient)
        return patient
    }

    suspend fun getPatient(id: String): Patient = patients.findById(id)
        ?: throw AppException.NotFound(code = "PATIENT_NOT_FOUND", message = "Patient not found")

    suspend fun listPatients(clinicId: String, includeArchived: Boolean = false): List<Patient> =
        patients.listForClinic(clinicId, includeArchived)

    suspend fun updatePatient(id: String, mutate: (Patient) -> Patient): Patient {
        val existing = getPatient(id)
        val updated = mutate(existing).copy(
            id = existing.id,
            clinicId = existing.clinicId,
            createdAt = existing.createdAt,
            updatedAt = Instant.now().toString(),
        )
        patients.update(updated)
        return updated
    }
}
