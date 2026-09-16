package com.clinicsystem.ai

/**
 * Turns a doctor's free-text note into structured dental-chart suggestions. One production
 * implementation ([ClaudeDentalNoteExtractor], calling the real Anthropic API); tests use a
 * hand-written fake instead of mocking the SDK's client classes, matching this codebase's
 * existing interface-plus-implementation shape (e.g. `MedicalConditionRepository`).
 */
fun interface DentalNoteExtractor {
    suspend fun extract(freeText: String): List<DentalChartSuggestion>
}
