package com.clinicsystem.xray

/** Matches the Flutter client's `XRayType` model. [extraJson] holds [views]/[tags]
 * (lists) and [inputRequired] (a small config map) as one opaque JSON object — same
 * reasoning as `Patient.clinicalDataJson`. */
data class XRayType(
    val id: String,
    val clinicId: String,
    val name: String,
    val category: String,
    val modality: String,
    val basePrice: Double,
    val reportPrice: Double,
    val extraJson: String,
)

/** Matches the Flutter client's `XRayRequest` model. [teethJson]/[resultFilePathsJson] are
 * small JSON arrays (tooth numbers / local file paths), round-tripped as-is. */
data class XRayRequest(
    val id: String,
    val clinicId: String,
    val patientId: String,
    val patientName: String,
    val xrayTypeId: String,
    val xrayTypeName: String,
    val category: String,
    val modality: String,
    val side: String?,
    val teethJson: String?,
    val arch: String?,
    val notes: String,
    val status: String,
    val date: String,
    val sentToAccountantDate: String?,
    val resultFilePathsJson: String?,
    val technicianNotes: String?,
    val withReport: Boolean,
    val totalPrice: Double,
    val basePrice: Double,
    val discount: Double,
    val requestedByDoctorId: String?,
    val requestedByDoctorName: String?,
    val isManualSend: Boolean,
    val sentToAccountant: Boolean,
    val paymentStatus: String,
    val paidAmount: Double,
    val manualSendNotes: String?,
    val createdAt: String,
    val updatedAt: String,
)
