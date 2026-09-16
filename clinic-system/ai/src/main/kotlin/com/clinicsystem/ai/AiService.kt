package com.clinicsystem.ai

import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.core.error.AppException
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("AiService")

/** A free-text note longer than this is rejected before it ever reaches Claude — generous enough
 * for a real dictated note, small enough to keep a single extraction call cheap and fast. */
const val MAX_EXTRACTION_TEXT_LENGTH = 4000

/** Same idea as [MAX_EXTRACTION_TEXT_LENGTH] but for [AiService.ask] — a typed question has no
 * reason to be this long; capped independently in case the two ever need different limits. */
const val MAX_QUESTION_LENGTH = 2000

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
 * [dentalNoteExtractorFactory]/[systemAssistantFactory] exist only so tests can substitute a fake
 * instead of constructing a real Claude-backed one (which would need a real API key and make real
 * network calls) — production code always uses the defaults.
 */
class AiService(
    config: AppConfig,
    dentalNoteExtractorFactory: (apiKey: String, model: String) -> DentalNoteExtractor = ::ClaudeDentalNoteExtractor,
    systemAssistantFactory: (apiKey: String, model: String) -> SystemAssistant = ::ClaudeSystemAssistant,
) {
    val model: String = config.aiModel

    private val mockMode: Boolean = config.aiMockMode
    private val available: Boolean = config.aiEnabled && (mockMode || config.anthropicApiKey != null)
    private val dentalNoteExtractor: DentalNoteExtractor? = when {
        !available -> null
        mockMode -> MockDentalNoteExtractor()
        else -> dentalNoteExtractorFactory(config.anthropicApiKey!!, model)
    }
    private val systemAssistant: SystemAssistant? = when {
        !available -> null
        mockMode -> MockSystemAssistant()
        else -> systemAssistantFactory(config.anthropicApiKey!!, model)
    }

    init {
        when {
            config.aiEnabled && mockMode -> logger.info("AI features enabled in MOCK mode — responses are fake, for demo purposes only.")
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

    /**
     * Answers a free-text staff question using only [tools] — built by the caller (see
     * `AiRoutes.kt`) from whatever that specific caller's own permissions allow, so the model
     * never even has the option of calling a tool for data this account can't already see through
     * the normal REST endpoints. Read-only by construction: nothing in this path writes anything.
     */
    suspend fun ask(question: String, tools: List<AiTool>): String {
        val assistant = systemAssistant
            ?: throw AppException.Unavailable(code = "AI_UNAVAILABLE", message = "AI features are not enabled on this server")
        val trimmed = question.trim()
        if (trimmed.isEmpty()) return ""
        if (trimmed.length > MAX_QUESTION_LENGTH) {
            throw AppException.Validation(
                code = "TEXT_TOO_LONG",
                message = "Question must be $MAX_QUESTION_LENGTH characters or fewer",
            )
        }
        return assistant.ask(trimmed, tools)
    }
}
