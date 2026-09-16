package com.clinicsystem.ai

import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.core.error.AppException
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("AiService")

/** A free-text note longer than this is rejected before it ever reaches Claude — generous enough
 * for a real dictated note, small enough to keep a single extraction call cheap and fast. */
const val MAX_EXTRACTION_TEXT_LENGTH = 4000

/**
 * Gatekeeper for every AI-assisted feature this server offers (clinical-note extraction, patient
 * lookup, ...). Nothing in this module ever calls the Anthropic API unless [isAvailable] is true,
 * so a clinic that never opts in — or hasn't provisioned a key yet — pays no cost, sends no data
 * off-box, and sees no behavior change: every existing feature (patients, notes, prescriptions,
 * ...) already works without this, and none of them depend on it.
 *
 * Two independent switches, both required:
 *  - [AppConfig.aiEnabled] — the server operator's opt-in (`AI_ENABLED=true`), off by default.
 *  - [AppConfig.anthropicApiKey] — must actually be configured (`ANTHROPIC_API_KEY`).
 *
 * A misconfiguration here (enabled with no key, or vice versa) is logged once at startup and
 * degrades to "unavailable" rather than failing server startup — unlike [AppConfig.jwtSecret],
 * AI is an optional convenience, not a security-critical setting the whole server should refuse
 * to start over.
 *
 * [dentalNoteExtractorFactory] exists only so tests can substitute a fake extractor instead of
 * constructing a real [ClaudeDentalNoteExtractor] (which would need a real API key and make real
 * network calls) — production code always uses the default.
 */
class AiService(
    config: AppConfig,
    dentalNoteExtractorFactory: (apiKey: String, model: String) -> DentalNoteExtractor = ::ClaudeDentalNoteExtractor,
) {
    val model: String = config.aiModel

    private val available: Boolean = config.aiEnabled && config.anthropicApiKey != null
    private val dentalNoteExtractor: DentalNoteExtractor? =
        if (available) dentalNoteExtractorFactory(config.anthropicApiKey!!, model) else null

    init {
        when {
            config.aiEnabled && config.anthropicApiKey == null ->
                logger.warn("AI_ENABLED is true but ANTHROPIC_API_KEY is not set — AI features stay unavailable.")
            !config.aiEnabled && config.anthropicApiKey != null ->
                logger.info("ANTHROPIC_API_KEY is set but AI_ENABLED is false — AI features stay off until enabled.")
            available -> logger.info("AI features enabled (model={}).", model)
            else -> logger.info("AI features disabled.")
        }
    }

    fun isAvailable(): Boolean = available

    /**
     * Turns a doctor's free-text note into dental-chart suggestions for the client to show for
     * confirmation — never written to a patient record here; the client applies an accepted
     * suggestion through its own existing (offline-first) patient-update path.
     */
    suspend fun extractDentalChartSuggestions(freeText: String): List<DentalChartSuggestion> {
        val extractor = dentalNoteExtractor
            ?: throw AppException.Unavailable(code = "AI_UNAVAILABLE", message = "AI features are not enabled on this server")
        val trimmed = freeText.trim()
        if (trimmed.isEmpty()) return emptyList()
        if (trimmed.length > MAX_EXTRACTION_TEXT_LENGTH) {
            throw AppException.Validation(
                code = "TEXT_TOO_LONG",
                message = "Note text must be $MAX_EXTRACTION_TEXT_LENGTH characters or fewer",
            )
        }
        return extractor.extract(trimmed)
    }
}
