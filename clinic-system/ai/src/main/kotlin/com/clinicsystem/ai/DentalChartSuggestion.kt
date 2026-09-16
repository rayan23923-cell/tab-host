package com.clinicsystem.ai

import kotlinx.serialization.Serializable

/**
 * One tooth's worth of dental-chart data as extracted from a doctor's free-text note (e.g. "upper
 * left first molar has decay on the occlusal surface"). Deliberately shaped to map straight onto
 * the Flutter client's existing `Patient.dentalChart`/`dentalSurfaces` maps (see
 * `clinic-app/lib/models/patient.dart`) — this is a *suggestion* the client shows the doctor to
 * confirm or edit, never applied automatically; saving it goes through the same
 * `PatientProvider.updatePatient` path (and the same offline-first queue) as a manual edit.
 */
@Serializable
data class DentalChartSuggestion(
    /** FDI two-digit tooth number, e.g. "16" for the upper right first permanent molar. */
    val toothId: String,
    /** Free-text condition label, e.g. "caries", "filled", "missing", "root_canal", "crown". */
    val condition: String,
    /** Affected surfaces using the standard M/D/B/L/O abbreviations, empty if none mentioned. */
    val surfaces: List<String> = emptyList(),
    /** Anything else worth keeping that doesn't fit the fields above, null if nothing extra. */
    val note: String? = null,
)

@Serializable
data class DentalChartSuggestions(
    val suggestions: List<DentalChartSuggestion> = emptyList(),
)
