package com.clinicsystem.patients

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

/**
 * Patient CRUD, scoped to one clinic at a time. Framework-agnostic on purpose — `:api`
 * translates HTTP into these calls.
 */
class PatientService(private val patients: PatientRepository) {

    suspend fun createPatient(
        clinicId: String,
        name: String,
        age: String,
        sex: String,
        createdById: String?,
        clinicalDataJson: String = "{}",
    ): Patient {
        val now = Instant.now().toString()
        val patient = Patient(
            id = Ids.newId(),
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
