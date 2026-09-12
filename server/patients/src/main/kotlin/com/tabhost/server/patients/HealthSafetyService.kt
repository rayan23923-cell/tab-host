package com.tabhost.server.patients

import com.tabhost.server.core.error.AppException
import com.tabhost.server.core.id.Ids
import com.tabhost.server.database.audit.AuditLog
import com.tabhost.server.database.audit.AuditLogRepository
import com.tabhost.server.patients.patient.PatientRepository
import com.tabhost.server.patients.safety.HealthSafetyCheck
import com.tabhost.server.patients.safety.HealthSafetyCheckRepository
import com.tabhost.server.patients.safety.HealthSafetyResult
import java.time.Instant

/**
 * The safety gate a patient must pass before a procedure. Kept separate from [PatientService]
 * because this is its own clinical workflow, not just another patient sub-resource.
 */
class HealthSafetyService(
    private val patients: PatientRepository,
    private val checks: HealthSafetyCheckRepository,
    private val auditLog: AuditLogRepository,
) {
    suspend fun performCheck(
        patientId: String,
        result: HealthSafetyResult,
        notes: String,
        medicalFlags: List<String>,
        actorUserId: String,
        ipAddress: String,
    ): HealthSafetyCheck {
        patients.findById(patientId)
            ?: throw AppException.NotFound(code = "PATIENT_NOT_FOUND", message = "Patient not found")

        val now = Instant.now().toString()
        val check = HealthSafetyCheck(
            id = Ids.newId(),
            patientId = patientId,
            checkDate = now,
            result = result,
            checkedByUserId = actorUserId,
            notes = notes,
            medicalFlags = medicalFlags,
            createdAt = now,
        )
        checks.insert(check)

        auditLog.record(
            AuditLog(
                id = Ids.newId(),
                userId = actorUserId,
                deviceId = "",
                action = "HEALTH_SAFETY_CHECK_CREATED",
                entityType = "patient",
                entityId = patientId,
                occurredAt = now,
                oldValue = null,
                newValue = "result=$result flags=${medicalFlags.joinToString(",")}",
                ipAddress = ipAddress,
            ),
        )

        return check
    }

    suspend fun listChecks(patientId: String): List<HealthSafetyCheck> = checks.listForPatient(patientId)
}
