package com.clinicsystem.ai

import com.clinicsystem.core.config.AppConfig
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("AiService")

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
 */
class AiService(config: AppConfig) {
    val model: String = config.aiModel

    private val available: Boolean = config.aiEnabled && config.anthropicApiKey != null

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
}
