package com.clinicsystem.queue

/** A named lane (e.g. "Window 1", "Doctor A") clinic staff create manually — not tied to a
 * ClinicUser/doctor account, mirroring the denormalized doctorId/doctorName pattern already used
 * on Appointment. [currentEntryId] is a denormalized reference to the [QueueEntry] currently
 * being served at this window, if any. */
data class QueueWindow(
    val id: String,
    val clinicId: String,
    val name: String,
    val sortOrder: Int,
    val status: String,
    val statusNote: String?,
    val currentEntryId: String?,
    val createdAt: String,
    val updatedAt: String,
) {
    companion object {
        val VALID_STATUSES = setOf("waiting", "serving", "cleaning", "break", "closed")
    }
}
