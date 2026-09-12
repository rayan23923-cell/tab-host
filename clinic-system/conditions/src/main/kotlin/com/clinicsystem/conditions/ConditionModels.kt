package com.clinicsystem.conditions

/** Matches the Flutter client's `MedicalCondition` model — a reference-catalog entry the
 * clinic picks from when recording a patient's medical history. */
data class MedicalCondition(
    val id: String,
    val clinicId: String,
    val name: String,
    val category: String,
    val imagePath: String?,
    val isLocked: Boolean,
)

/** Matches the Flutter client's `OralCondition` model — same shape as [MedicalCondition],
 * a separate catalog (dental/oral-specific conditions rather than general medical history). */
data class OralCondition(
    val id: String,
    val clinicId: String,
    val name: String,
    val category: String,
    val imagePath: String?,
    val isLocked: Boolean,
)
