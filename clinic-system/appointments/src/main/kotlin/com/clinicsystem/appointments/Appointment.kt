package com.clinicsystem.appointments

/**
 * A scheduled future visit — distinct from `:queue`, which tracks who is physically waiting
 * right now. Nothing in the Flutter client models this yet (there is no appointments screen to
 * mirror, unlike every other domain here), so the shape below is this server's own design:
 * typed columns throughout, no opaque JSON blob, since there is no existing nested client shape
 * to preserve.
 */
data class Appointment(
    val id: String,
    val clinicId: String,
    val patientId: String?,
    val patientName: String,
    val doctorId: String?,
    val doctorName: String?,
    val scheduledAt: String,
    val durationMinutes: Int,
    val status: String,
    val notes: String,
    /** Null until a reminder has actually been sent for this appointment. */
    val reminderSentAt: String?,
    val createdById: String?,
    val createdAt: String,
    val updatedAt: String,
) {
    companion object {
        val VALID_STATUSES = setOf("scheduled", "confirmed", "completed", "cancelled", "no_show")
    }
}
