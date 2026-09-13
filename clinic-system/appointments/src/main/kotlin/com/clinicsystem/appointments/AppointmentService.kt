package com.clinicsystem.appointments

import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.id.Ids
import java.time.Instant

/**
 * Appointment CRUD plus the reminder bookkeeping a scheduler (e.g. a periodic job in
 * clinic-host calling [dueForReminder] then [markReminderSent] after actually sending each SMS)
 * needs. Framework-agnostic on purpose, matching every other service here.
 */
class AppointmentService(private val appointments: AppointmentRepository) {

    /**
     * @param id lets an offline-first client supply its own id, matching every other domain's
     * `createX` here. Rejected with [AppException.Conflict] if already in use.
     */
    suspend fun createAppointment(
        clinicId: String,
        patientId: String?,
        patientName: String,
        doctorId: String?,
        doctorName: String?,
        scheduledAt: String,
        durationMinutes: Int,
        notes: String,
        createdById: String?,
        id: String? = null,
    ): Appointment {
        if (id != null && appointments.findById(id) != null) {
            throw AppException.Conflict(code = "APPOINTMENT_ID_TAKEN", message = "An appointment with this id already exists")
        }
        require(durationMinutes > 0) { "durationMinutes must be positive" }
        val now = Instant.now().toString()
        val appointment = Appointment(
            id = id ?: Ids.newId(),
            clinicId = clinicId,
            patientId = patientId,
            patientName = patientName,
            doctorId = doctorId,
            doctorName = doctorName,
            scheduledAt = scheduledAt,
            durationMinutes = durationMinutes,
            status = "scheduled",
            notes = notes,
            reminderSentAt = null,
            createdById = createdById,
            createdAt = now,
            updatedAt = now,
        )
        appointments.insert(appointment)
        return appointment
    }

    suspend fun getAppointment(id: String): Appointment = appointments.findById(id)
        ?: throw AppException.NotFound(code = "APPOINTMENT_NOT_FOUND", message = "Appointment not found")

    suspend fun listAppointments(clinicId: String): List<Appointment> = appointments.listForClinic(clinicId)

    /** Appointments in [clinicId] between now and [withinHours] from now that still need a
     * reminder — see [Appointment.reminderSentAt]'s doc comment for why "due" excludes anything
     * already reminded or already closed out. */
    suspend fun dueForReminder(clinicId: String, withinHours: Long): List<Appointment> {
        val now = Instant.now()
        return appointments.listDueForReminder(
            clinicId = clinicId,
            fromInclusive = now.toString(),
            toInclusive = now.plusSeconds(withinHours * 3600).toString(),
        )
    }

    suspend fun markReminderSent(id: String): Appointment {
        getAppointment(id) // 404s if missing
        appointments.markReminderSent(id, Instant.now().toString())
        return getAppointment(id)
    }

    suspend fun updateDetails(
        id: String,
        patientId: String?,
        patientName: String,
        doctorId: String?,
        doctorName: String?,
        scheduledAt: String,
        durationMinutes: Int,
        notes: String,
    ): Appointment {
        getAppointment(id) // 404s if missing
        require(durationMinutes > 0) { "durationMinutes must be positive" }
        appointments.updateDetails(
            id = id,
            patientId = patientId,
            patientName = patientName,
            doctorId = doctorId,
            doctorName = doctorName,
            scheduledAt = scheduledAt,
            durationMinutes = durationMinutes,
            notes = notes,
            updatedAt = Instant.now().toString(),
        )
        return getAppointment(id)
    }

    suspend fun updateStatus(id: String, status: String): Appointment {
        if (status !in Appointment.VALID_STATUSES) {
            throw AppException.Validation(code = "INVALID_STATUS", message = "Unknown appointment status: $status")
        }
        getAppointment(id) // 404s if missing
        appointments.updateStatus(id, status, Instant.now().toString())
        return getAppointment(id)
    }

    suspend fun deleteAppointment(id: String) {
        getAppointment(id) // 404s if missing
        appointments.delete(id)
    }
}
