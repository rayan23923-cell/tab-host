package com.clinicsystem.ai

/**
 * Fake stand-ins for [ClaudeDentalNoteExtractor]/[ClaudeSystemAssistant], used when
 * [com.clinicsystem.core.config.AppConfig.aiMockMode] is on. Every response is clearly marked as
 * a demo — this exists so a deployment without an Anthropic key yet can still click through the
 * AI-assisted UI end to end (client → server → "AI" → client) and see it respond to real input,
 * not to pretend real clinical reasoning happened.
 */

private const val DEMO_NOTE = "Demo suggestion — no Anthropic API key configured yet"

/** Only real "understanding" here is a couple of keyword guesses — good enough to look
 * input-aware for a demo, not a substitute for [ClaudeDentalNoteExtractor]'s actual model call. */
private val MOCK_KEYWORD_CONDITIONS = listOf(
    listOf("root canal", "root-canal") to "root_canal",
    listOf("decay", "caries", "cavity") to "decayed",
    listOf("missing", "extract") to "missing",
    listOf("crown") to "crowned",
    listOf("bridge") to "bridge",
    listOf("implant") to "implant",
    listOf("fill") to "filled",
    listOf("non-vital", "non vital", "necrotic") to "non_vital",
)

/** FDI two-digit tooth numbers: quadrant 1-4, tooth 1-8 within it. */
private val FDI_TOOTH_REGEX = Regex("\\b([1-4][1-8])\\b")

class MockDentalNoteExtractor : DentalNoteExtractor {
    override suspend fun extract(freeText: String): List<DentalChartSuggestion> {
        val lower = freeText.lowercase()
        val condition = MOCK_KEYWORD_CONDITIONS.firstOrNull { (keywords, _) -> keywords.any { it in lower } }?.second ?: "healthy"
        val toothIds = FDI_TOOTH_REGEX.findAll(freeText).map { it.value }.distinct().take(5).toList()

        if (toothIds.isEmpty()) {
            return listOf(DentalChartSuggestion(toothId = "11", condition = condition, note = DEMO_NOTE))
        }
        return toothIds.map { toothId -> DentalChartSuggestion(toothId = toothId, condition = condition, note = DEMO_NOTE) }
    }
}

class MockSystemAssistant : SystemAssistant {
    override suspend fun ask(question: String, tools: List<AiTool>): String =
        "[Demo mode — no Anthropic API key configured] This confirms the AI Assistant is wired up " +
            "correctly end to end. Your question was: \"$question\". Add a real Anthropic API key " +
            "in clinic-host's Advanced settings to get an actual answer."
}
