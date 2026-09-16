package com.clinicsystem.ai

import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.core.error.AppException
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class AiServiceTest {

    @Test
    fun `unavailable when AI_ENABLED is false, even with a key configured`() {
        val service = AiService(testConfig(aiEnabled = false, anthropicApiKey = "sk-ant-test"))
        assertFalse(service.isAvailable())
    }

    @Test
    fun `unavailable when enabled but no key is configured`() {
        val service = AiService(testConfig(aiEnabled = true, anthropicApiKey = null))
        assertFalse(service.isAvailable())
    }

    @Test
    fun `available only when both enabled and a key is configured`() {
        val service = AiService(testConfig(aiEnabled = true, anthropicApiKey = "sk-ant-test"))
        assertTrue(service.isAvailable())
    }

    @Test
    fun `exposes the configured model id`() {
        val service = AiService(testConfig(aiEnabled = true, anthropicApiKey = "sk-ant-test", aiModel = "claude-sonnet-5"))
        assertEquals("claude-sonnet-5", service.model)
    }

    @Test
    fun `extractDentalChartSuggestions throws Unavailable when AI is off`() = runTest {
        val service = AiService(testConfig(aiEnabled = false, anthropicApiKey = null))
        assertFailsWith<AppException.Unavailable> { service.extractDentalChartSuggestions("upper right molar has caries") }
    }

    @Test
    fun `extractDentalChartSuggestions rejects text over the length limit`() = runTest {
        val fake = DentalNoteExtractor { fail("should not be called for oversized input") }
        val service = AiService(testConfig(aiEnabled = true, anthropicApiKey = "sk-ant-test"), dentalNoteExtractorFactory = { _, _ -> fake })
        val tooLong = "a".repeat(MAX_EXTRACTION_TEXT_LENGTH + 1)
        assertFailsWith<AppException.Validation> { service.extractDentalChartSuggestions(tooLong) }
    }

    @Test
    fun `extractDentalChartSuggestions returns an empty list for blank text without calling the extractor`() = runTest {
        val fake = DentalNoteExtractor { fail("should not be called for blank input") }
        val service = AiService(testConfig(aiEnabled = true, anthropicApiKey = "sk-ant-test"), dentalNoteExtractorFactory = { _, _ -> fake })
        assertEquals(emptyList(), service.extractDentalChartSuggestions("   "))
    }

    @Test
    fun `extractDentalChartSuggestions delegates trimmed text to the extractor`() = runTest {
        var receivedText: String? = null
        val expected = listOf(DentalChartSuggestion(toothId = "16", condition = "caries", surfaces = listOf("O")))
        val fake = DentalNoteExtractor { text ->
            receivedText = text
            expected
        }
        val service = AiService(testConfig(aiEnabled = true, anthropicApiKey = "sk-ant-test"), dentalNoteExtractorFactory = { _, _ -> fake })

        val result = service.extractDentalChartSuggestions("  upper right first molar has occlusal caries  ")

        assertEquals("upper right first molar has occlusal caries", receivedText)
        assertEquals(expected, result)
    }

    @Test
    fun `ask throws Unavailable when AI is off`() = runTest {
        val service = AiService(testConfig(aiEnabled = false, anthropicApiKey = null))
        assertFailsWith<AppException.Unavailable> { service.ask("how many patients today?", emptyList()) }
    }

    @Test
    fun `ask rejects a question over the length limit`() = runTest {
        val fake = SystemAssistant { _, _ -> fail("should not be called for oversized input") }
        val service = AiService(testConfig(aiEnabled = true, anthropicApiKey = "sk-ant-test"), systemAssistantFactory = { _, _ -> fake })
        assertFailsWith<AppException.Validation> { service.ask("a".repeat(MAX_QUESTION_LENGTH + 1), emptyList()) }
    }

    @Test
    fun `ask returns an empty string for blank text without calling the assistant`() = runTest {
        val fake = SystemAssistant { _, _ -> fail("should not be called for blank input") }
        val service = AiService(testConfig(aiEnabled = true, anthropicApiKey = "sk-ant-test"), systemAssistantFactory = { _, _ -> fake })
        assertEquals("", service.ask("   ", emptyList()))
    }

    @Test
    fun `ask delegates the trimmed question and the given tools to the assistant`() = runTest {
        var receivedQuestion: String? = null
        var receivedTools: List<AiTool>? = null
        val tool = AiTool(name = "list_patients", description = "d") { "[]" }
        val fake = SystemAssistant { question, tools ->
            receivedQuestion = question
            receivedTools = tools
            "3 patients today"
        }
        val service = AiService(testConfig(aiEnabled = true, anthropicApiKey = "sk-ant-test"), systemAssistantFactory = { _, _ -> fake })

        val result = service.ask("  how many patients today?  ", listOf(tool))

        assertEquals("how many patients today?", receivedQuestion)
        assertEquals(listOf(tool), receivedTools)
        assertEquals("3 patients today", result)
    }

    private fun fail(message: String): Nothing = throw AssertionError(message)

    private fun testConfig(aiEnabled: Boolean, anthropicApiKey: String?, aiModel: String = "claude-opus-5"): AppConfig =
        AppConfig.load(env = { key ->
            when (key) {
                "AI_ENABLED" -> aiEnabled.toString()
                "ANTHROPIC_API_KEY" -> anthropicApiKey
                "AI_MODEL" -> aiModel
                else -> null
            }
        })
}
