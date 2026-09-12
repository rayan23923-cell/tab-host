package com.clinicsystem.laboratory

/** Matches the Flutter client's `LabRequest` model — a patient's order for one or more tests
 * (or a group/offer). [testIdsJson] is a JSON array of test ids; [resultsJson] is a JSON object
 * mapping test id to its recorded result value. */
data class LabRequest(
    val id: String,
    val clinicId: String,
    val patientId: String,
    val patientName: String,
    val testIdsJson: String,
    val groupId: String?,
    val groupName: String?,
    val type: String,
    val status: String,
    val date: String,
    val sentToAccountantDate: String?,
    val technicianNotes: String?,
    val sampleType: String?,
    val resultsJson: String,
    val totalPrice: Double,
    val basePrice: Double,
    val discount: Double,
    val requestedByDoctorId: String?,
    val requestedByDoctorName: String?,
    val sentToAccountant: Boolean,
    val paymentStatus: String,
    val paidAmount: Double,
    val createdAt: String,
    val updatedAt: String,
)
