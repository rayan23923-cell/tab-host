package com.tabhost.server.database

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class StorageHealthTest {

    @Test
    fun `classifies usage thresholds as specified`() {
        assertEquals(StorageHealth.Level.OK, StorageHealth.classify(0))
        assertEquals(StorageHealth.Level.OK, StorageHealth.classify(69))
        assertEquals(StorageHealth.Level.WARNING, StorageHealth.classify(70))
        assertEquals(StorageHealth.Level.WARNING, StorageHealth.classify(84))
        assertEquals(StorageHealth.Level.CRITICAL_WARNING, StorageHealth.classify(85))
        assertEquals(StorageHealth.Level.CRITICAL_WARNING, StorageHealth.classify(94))
        assertEquals(StorageHealth.Level.CRITICAL, StorageHealth.classify(95))
        assertEquals(StorageHealth.Level.CRITICAL, StorageHealth.classify(100))
    }

    @Test
    fun `check reports sane numbers for a real directory`() {
        val status = StorageHealth.check(File(System.getProperty("java.io.tmpdir")))

        assertTrue(status.totalBytes > 0)
        assertTrue(status.freeBytes in 0..status.totalBytes)
        assertTrue(status.usedPercent in 0..100)
    }
}
