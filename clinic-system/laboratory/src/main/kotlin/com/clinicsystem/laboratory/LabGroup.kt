package com.clinicsystem.laboratory

/** Matches the Flutter client's `LabGroup` model — a priced bundle ("group") or discounted
 * bundle ("offer") of tests. [testIdsJson] is a JSON array of [LabTest] ids. */
data class LabGroup(
    val id: String,
    val clinicId: String,
    val name: String,
    val type: String,
    val price: Double,
    val description: String,
    val testIdsJson: String,
)
