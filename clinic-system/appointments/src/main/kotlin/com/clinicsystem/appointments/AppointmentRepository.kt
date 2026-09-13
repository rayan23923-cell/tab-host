package com.clinicsystem.appointments

interface AppointmentRepository {
    suspend fun insert(appointment: Appointment)
    suspend fun findById(id: String): Appointment?
    suspend fun listForClinic(clinicId: String): List<Appointment>

    /** Appointments in this clinic scheduled between [fromInclusive] and [toInclusive] (compared
     * as plain ISO-8601 strings, which sort correctly lexicographically) that have never had a
     * reminder sent and aren't already cancelled/completed/no-show — the exact set a reminder
     * job should consider "due". */
    suspend fun listDueForReminder(clinicId: String, fromInclusive: String, toInclusive: String): List<Appointment>

    suspend fun updateDetails(
        id: String,
        patientId: String?,
        patientName: String,
        doctorId: String?,
        doctorName: String?,
        scheduledAt: String,
        durationMinutes: Int,
        notes: String,
        updatedAt: String,
    )

    suspend fun updateStatus(id: String, status: String, updatedAt: String)
    suspend fun markReminderSent(id: String, sentAt: String)
    suspend fun delete(id: String)
}
