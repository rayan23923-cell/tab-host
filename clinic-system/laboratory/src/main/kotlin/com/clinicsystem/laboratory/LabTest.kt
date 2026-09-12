package com.clinicsystem.laboratory

/**
 * Matches the Flutter client's `LabTest` model. [extraJson] holds the pile of optional,
 * never-queried-individually metadata (normal ranges by sex, panic values, reagent type,
 * formula, description, input options, default value, abnormal-findings map) as one opaque
 * JSON object — same reasoning as `Patient.clinicalDataJson`.
 */
data class LabTest(
    val id: String,
    val clinicId: String,
    val name: String,
    val department: String,
    val category: String,
    val sampleType: String,
    val unit: String,
    val normalRange: String,
    val price: Double,
    val inputType: String,
    val extraJson: String,
)
