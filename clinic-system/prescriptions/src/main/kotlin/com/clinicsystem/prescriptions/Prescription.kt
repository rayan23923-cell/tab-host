package com.clinicsystem.prescriptions

/**
 * Matches the Flutter client's `Prescription` model. [drugsJson] is a JSON array of the
 * client's `Drug` objects (id/name/instructions/category/allergyTags/isPregnancyWarning) —
 * stored as one opaque blob rather than a join table, same reasoning as `Patient.clinicalDataJson`:
 * the server never queries into it, it only round-trips whatever the client already assembled.
 */
data class Prescription(
    val id: String,
    val clinicId: String,
    val patientId: String?,
    val patientName: String,
    val age: String,
    val sex: String,
    val notes: String,
    val prefix: String,
    val suffix: String,
    val requestedByDoctorId: String?,
    val requestedByDoctorName: String?,
    val status: String,
    val date: String,
    val drugsJson: String,
    val createdById: String?,
    val createdAt: String,
    val updatedAt: String,
)
