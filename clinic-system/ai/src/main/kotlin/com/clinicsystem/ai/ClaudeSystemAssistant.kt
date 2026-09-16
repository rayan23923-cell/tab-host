package com.clinicsystem.ai

import com.anthropic.client.AnthropicClient
import com.anthropic.client.okhttp.AnthropicOkHttpClient
import com.anthropic.core.JsonValue
import com.anthropic.models.messages.ContentBlockParam
import com.anthropic.models.messages.MessageCreateParams
import com.anthropic.models.messages.MessageParam
import com.anthropic.models.messages.Tool
import com.anthropic.models.messages.ToolResultBlockParam
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("ClaudeSystemAssistant")

private const val SYSTEM_PROMPT = """
You are a clinic staff assistant. Answer the user's question about this clinic's own data using
only the provided tools — never guess or invent patient, financial, or operational information
that a tool didn't return. If no tool can answer the question, say so plainly instead of guessing.
Keep answers short and direct, in the same language as the question.
"""

/** A runaway tool loop (Claude repeatedly calling tools without ever answering) stops here rather
 * than spending tokens indefinitely. */
private const val MAX_TOOL_ITERATIONS = 6

/**
 * Runs a standard manual tool-use loop: send the question, execute whatever tools Claude asks
 * for, feed the results back, repeat until Claude answers in plain text (or the iteration cap is
 * hit). Not the beta Tool Runner: the tool set here is rebuilt per request (from the caller's own
 * permissions — see `AiTool`'s doc comment), which the runner's annotated-class-per-tool model
 * doesn't fit as directly as just building `Tool`s inline.
 */
class ClaudeSystemAssistant(apiKey: String, private val model: String) : SystemAssistant {
    private val client: AnthropicClient = AnthropicOkHttpClient.builder().apiKey(apiKey).build()

    override suspend fun ask(question: String, tools: List<AiTool>): String = withContext(Dispatchers.IO) {
        val toolsByName = tools.associateBy { it.name }
        val messages = mutableListOf(
            MessageParam.builder().role(MessageParam.Role.USER).content(question).build(),
        )

        repeat(MAX_TOOL_ITERATIONS) {
            val paramsBuilder = MessageCreateParams.builder()
                .model(model)
                .maxTokens(2048L)
                .system(SYSTEM_PROMPT.trim())
                .messages(messages)
            tools.forEach { paramsBuilder.addTool(it.toSdkTool()) }

            val response = client.messages().create(paramsBuilder.build())
            messages.add(MessageParam.builder().role(MessageParam.Role.ASSISTANT).contentOfBlockParams(response.content().map { it.toParam() }).build())

            val toolUseBlocks = response.content().mapNotNull { it.toolUse().orElse(null) }
            if (toolUseBlocks.isEmpty()) {
                return@withContext response.content()
                    .asSequence()
                    .mapNotNull { it.text().orElse(null)?.text() }
                    .firstOrNull()
                    ?: ""
            }

            val resultBlocks = toolUseBlocks.map { toolUse ->
                val tool = toolsByName[toolUse.name()]
                val resultText = if (tool == null) {
                    "Unknown tool: ${toolUse.name()}"
                } else {
                    try {
                        tool.execute(toolUse._input().asMap())
                    } catch (e: Exception) {
                        logger.warn("AI tool '{}' failed: {}", tool.name, e.message, e)
                        "Tool failed: ${e.message}"
                    }
                }
                ContentBlockParam.ofToolResult(
                    ToolResultBlockParam.builder().toolUseId(toolUse.id()).content(resultText).build(),
                )
            }
            messages.add(MessageParam.builder().role(MessageParam.Role.USER).contentOfBlockParams(resultBlocks).build())
        }

        logger.warn("AI system assistant hit the tool-iteration cap without answering")
        "Could not produce an answer — please rephrase the question."
    }
}

private fun AiTool.toSdkTool(): Tool {
    val propertiesBuilder = Tool.InputSchema.Properties.builder()
    properties.forEach { (propertyName, schema) -> propertiesBuilder.putAdditionalProperty(propertyName, JsonValue.from(schema)) }
    return Tool.builder()
        .name(name)
        .description(description)
        .inputSchema(Tool.InputSchema.builder().properties(propertiesBuilder.build()).required(required).build())
        .build()
}

/** Reads a tool call's `input` (a [JsonValue] object) as a plain `Map<String, Any?>` for
 * [AiTool.execute] — kept as one small conversion point rather than spreading `JsonValue`
 * handling across every tool implementation. */
private fun JsonValue.asMap(): Map<String, Any?> =
    @Suppress("UNCHECKED_CAST")
    (this.convert(Map::class.java) as? Map<String, Any?>) ?: emptyMap()
