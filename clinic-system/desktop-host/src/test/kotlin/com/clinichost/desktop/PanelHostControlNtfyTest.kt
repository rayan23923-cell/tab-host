package com.clinichost.desktop

import com.clinicsystem.api.push.NtfySettings
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class PanelHostControlNtfyTest {
    private val dir = createTempDirectory("panel").toFile()
    private val control = PanelHostControl(dir)

    @AfterTest
    fun tearDown() {
        dir.deleteRecursively()
    }

    @Test
    fun `off by default, and the panel's file is read live`() {
        assertFalse(control.ntfy().enabled)
        assertEquals(NtfySettings.DEFAULT_SERVER, control.ntfy().server)
        File(dir, "panel-config.txt").writeText("NTFY_ENABLED=1\nNTFY_TOPIC=azo-abc\nNTFY_TOKEN=tk_1\n")
        assertEquals(NtfySettings(true, NtfySettings.DEFAULT_SERVER, "azo-abc", "tk_1", false), control.ntfy())
    }

    @Test
    fun `bad values are refused before they reach the panel`() {
        assertFailsWith<IllegalArgumentException> { control.apply(mapOf("NTFY_TOPIC" to "قناة")) }
        assertFailsWith<IllegalArgumentException> { control.apply(mapOf("NTFY_SERVER" to "ntfy.sh")) }
        assertFalse(File(dir, "settings.request").exists())
        control.apply(mapOf("NTFY_ENABLED" to "true", "NTFY_TOPIC" to ""))
        assertTrue("NTFY_ENABLED=1" in File(dir, "settings.request").readText())
    }
}
