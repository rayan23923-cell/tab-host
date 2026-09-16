package com.clinicsystem.ai

import com.clinicsystem.core.config.AppConfig
import kotlin.test.Test
import kotlin.test.assertEquals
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
