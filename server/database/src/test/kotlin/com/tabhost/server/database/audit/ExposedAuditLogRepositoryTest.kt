package com.tabhost.server.database.audit

import com.tabhost.server.core.config.AppConfig
import com.tabhost.server.database.DataSourceFactory
import com.tabhost.server.database.DatabaseFactory
import com.tabhost.server.database.migration.DatabaseMigrations
import com.tabhost.server.database.migration.MigrationRunner
import java.nio.file.Files
import kotlinx.coroutines.test.runTest
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class ExposedAuditLogRepositoryTest {

    private lateinit var dbFile: java.io.File

    @BeforeTest
    fun setUp() {
        dbFile = Files.createTempFile("tabhost-audit-test", ".db").toFile()
        dbFile.delete()
    }

    @AfterTest
    fun tearDown() {
        dbFile.delete()
    }

    private fun freshRepository(): ExposedAuditLogRepository {
        val config = AppConfig.load(env = { key -> if (key == "DATABASE_PATH") dbFile.absolutePath else null })
        val dataSource = DataSourceFactory.create(config)
        MigrationRunner(dataSource).migrate(DatabaseMigrations.all())
        return ExposedAuditLogRepository(DatabaseFactory.connect(dataSource))
    }

    @Test
    fun `records an entry and finds it by entity`() = runTest {
        val repository = freshRepository()
        repository.record(
            AuditLog(
                id = "a1",
                userId = "u1",
                deviceId = "d1",
                action = "PATIENT_CREATED",
                entityType = "patient",
                entityId = "p1",
                occurredAt = "2026-01-01T00:00:00Z",
                oldValue = null,
                newValue = "fullName=John Doe",
                ipAddress = "192.168.1.10",
            ),
        )

        val forEntity = repository.findForEntity("patient", "p1")
        assertEquals(1, forEntity.size)
        assertEquals("PATIENT_CREATED", forEntity.single().action)

        val forUser = repository.findForUser("u1")
        assertEquals(1, forUser.size)
    }

    @Test
    fun `orders entries newest first`() = runTest {
        val repository = freshRepository()
        repository.record(
            AuditLog("a1", "u1", "d1", "PATIENT_CREATED", "patient", "p1", "2026-01-01T00:00:00Z", null, "v1", ""),
        )
        repository.record(
            AuditLog("a2", "u1", "d1", "PATIENT_UPDATED", "patient", "p1", "2026-01-02T00:00:00Z", "v1", "v2", ""),
        )

        val entries = repository.findForEntity("patient", "p1")
        assertEquals(listOf("PATIENT_UPDATED", "PATIENT_CREATED"), entries.map { it.action })
        assertTrue(entries[0].occurredAt > entries[1].occurredAt)
    }
}
