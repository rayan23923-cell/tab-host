package com.clinicsystem.ai

import com.anthropic.client.AnthropicClient
import com.anthropic.client.okhttp.AnthropicOkHttpClient
import com.anthropic.core.JsonValue
import com.anthropic.models.messages.JsonOutputFormat
import com.anthropic.models.messages.MessageCreateParams
import com.anthropic.models.messages.OutputConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("ClaudeDentalNoteExtractor")

/** Exactly the status vocabulary the Flutter client's own tooth-status picker offers (see
 * `_buildToothStatusTab` in `patient_details_screen.dart`) — a suggestion using any other word
 * wouldn't match a selectable chip when the doctor reviews it. */
private val DENTAL_CONDITIONS = listOf(
    "healthy", "decayed", "filled", "missing", "crowned", "bridge",
    "to_be_extracted", "implant", "non_vital", "root_canal",
)

private val SYSTEM_PROMPT = """
You turn a dentist's short spoken or typed note into structured dental-chart entries.
Extract every tooth mentioned. Use FDI two-digit tooth numbering. `condition` must be exactly one
of: ${DENTAL_CONDITIONS.joinToString(", ")} — pick the closest match (e.g. "caries"/"cavity" means
"decayed") and put anything that doesn't fit that vocabulary in `note` instead. Use the standard
M/D/B/L/O surface abbreviations only for surfaces the note actually mentions. If nothing in the
note maps to a specific tooth, return an empty suggestions list rather than guessing.
""".trimIndent()

/** JSON Schema for [DentalChartSuggestions] — kept separate from the Kotlin data class rather
 * than auto-derived from it, so this doesn't depend on how the SDK's Jackson-based schema
 * generation happens to treat a Kotlin data class. */
private val RESPONSE_SCHEMA: Map<String, Any> = mapOf(
    "type" to "object",
    "properties" to mapOf(
        "suggestions" to mapOf(
            "type" to "array",
            "items" to mapOf(
                "type" to "object",
                "properties" to mapOf(
                    "toothId" to mapOf(
                        "type" to "string",
                        "description" to "FDI two-digit tooth number, e.g. \"16\"",
                    ),
                    "condition" to mapOf(
                        "type" to "string",
                        "enum" to DENTAL_CONDITIONS,
                    ),
                    "surfaces" to mapOf(
                        "type" to "array",
                        "items" to mapOf("type" to "string", "enum" to listOf("M", "D", "B", "L", "O")),
                    ),
                    "note" to mapOf("type" to listOf("string", "null")),
                ),
                "required" to listOf("toothId", "condition", "surfaces", "note"),
                "additionalProperties" to false,
            ),
        ),
    ),
    "required" to listOf("suggestions"),
    "additionalProperties" to false,
)

/**
 * Calls Claude with a manual JSON Schema (via `output_config.format`) instead of
 * `.outputConfig(DentalChartSuggestions::class.java)`'s auto-derived-from-class overload — that
 * overload is only documented for Java records/POJOs, and this way the response shape is
 * guaranteed by an explicit schema regardless of how the SDK's reflection handles a Kotlin data
 * class. The response is parsed with kotlinx.serialization, not Jackson, for the same reason.
 */
class ClaudeDentalNoteExtractor(apiKey: String, private val model: String) : DentalNoteExtractor {
    private val client: AnthropicClient = AnthropicOkHttpClient.builder().apiKey(apiKey).build()
    private val json = Json { ignoreUnknownKeys = true }

    override suspend fun extract(freeText: String): List<DentalChartSuggestion> = withContext(Dispatchers.IO) {
        val params = MessageCreateParams.builder()
            .model(model)
            .maxTokens(2048L)
            .system(SYSTEM_PROMPT)
            .outputConfig(
                OutputConfig.builder()
                    .format(JsonOutputFormat.builder().schema(JsonValue.from(RESPONSE_SCHEMA)).build())
                    .build(),
            )
            .addUserMessage(freeText)
            .build()

        val response = client.messages().create(params)
        val rawText = response.content()
            .asSequence()
            .mapNotNull { block -> block.text().orElse(null)?.text() }
            .firstOrNull()

        if (rawText == null) {
            logger.warn("Claude response had no text block to parse (stopReason={})", response.stopReason())
            return@withContext emptyList()
        }

        try {
            json.decodeFromString(DentalChartSuggestions.serializer(), rawText).suggestions
        } catch (e: Exception) {
            logger.warn("Could not parse Claude's structured response as DentalChartSuggestions: {}", rawText, e)
            emptyList()
        }
    }
}
