package com.clinicsystem.patients

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import com.clinicsystem.database.audit.AuditLog
import com.clinicsystem.database.audit.AuditLogRepository
import java.time.Instant

/**
 * Patient CRUD, scoped to one clinic at a time. Framework-agnostic on purpose — `:api`
 * translates HTTP into these calls. Every mutation writes an audit entry: [actorUserId] and
 * [ipAddress] identify who did it, straight from the caller's authenticated request.
 */
class PatientService(
    private val patients: PatientRepository,
    private val auditLog: AuditLogRepository,
) {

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
        actorUserId: String,
        ipAddress: String,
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
            sharedWithDoctorIds = emptyList(),
            nextVisit = null,
            nextVisitEnd = null,
            clinicalDataJson = clinicalDataJson,
            createdAt = now,
            updatedAt = now,
        )
        patients.insert(patient)
        audit(patient.clinicId, actorUserId, ipAddress, "PATIENT_CREATED", patient.id, null, "name=$name")
        return patient
    }

    suspend fun getPatient(id: String): Patient = patients.findById(id)
        ?: throw AppException.NotFound(code = "PATIENT_NOT_FOUND", message = "Patient not found")

    suspend fun listPatients(clinicId: String, includeArchived: Boolean = false): List<Patient> =
        patients.listForClinic(clinicId, includeArchived)

    suspend fun updatePatient(
        id: String,
        actorUserId: String,
        ipAddress: String,
        mutate: (Patient) -> Patient,
    ): Patient {
        val existing = getPatient(id)
        val updated = mutate(existing).copy(
            id = existing.id,
            clinicId = existing.clinicId,
            createdAt = existing.createdAt,
            updatedAt = Instant.now().toString(),
        )
        patients.update(updated)
        audit(existing.clinicId, actorUserId, ipAddress, "PATIENT_UPDATED", id, "name=${existing.name}", "name=${updated.name}")
        return updated
    }

    /** Grants [doctorIds] collaborative access to this case, additive to whoever already has it —
     * repeats are harmless ([distinct]). Returns the updated patient so the route can broadcast
     * exactly which doctors were newly notified. */
    suspend fun shareWithDoctors(id: String, doctorIds: List<String>, actorUserId: String, ipAddress: String): Patient {
        val existing = getPatient(id)
        val updated = existing.copy(
            sharedWithDoctorIds = (existing.sharedWithDoctorIds + doctorIds).distinct(),
            updatedAt = Instant.now().toString(),
        )
        patients.update(updated)
        audit(
            existing.clinicId, actorUserId, ipAddress, "PATIENT_SHARED", id,
            existing.sharedWithDoctorIds.joinToString(","), updated.sharedWithDoctorIds.joinToString(","),
        )
        return updated
    }

    suspend fun unshareWithDoctor(id: String, doctorId: String, actorUserId: String, ipAddress: String): Patient {
        val existing = getPatient(id)
        val updated = existing.copy(
            sharedWithDoctorIds = existing.sharedWithDoctorIds - doctorId,
            updatedAt = Instant.now().toString(),
        )
        patients.update(updated)
        audit(
            existing.clinicId, actorUserId, ipAddress, "PATIENT_UNSHARED", id,
            existing.sharedWithDoctorIds.joinToString(","), updated.sharedWithDoctorIds.joinToString(","),
        )
        return updated
    }

    private suspend fun audit(
        clinicId: String,
        actorUserId: String,
        ipAddress: String,
        action: String,
        entityId: String,
        oldValue: String?,
        newValue: String?,
    ) {
        auditLog.record(
            AuditLog(
                id = Ids.newId(),
                clinicId = clinicId,
                userId = actorUserId,
                action = action,
                entityType = "patient",
                entityId = entityId,
                occurredAt = Instant.now().toString(),
                oldValue = oldValue,
                newValue = newValue,
                ipAddress = ipAddress,
            ),
        )
    }
}
