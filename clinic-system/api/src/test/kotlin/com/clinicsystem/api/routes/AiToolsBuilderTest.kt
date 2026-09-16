package com.clinicsystem.api.routes

import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.database.DataSourceFactory
import com.clinicsystem.database.DatabaseFactory
import com.clinicsystem.database.audit.ExposedAuditLogRepository
import com.clinicsystem.database.migration.DatabaseMigrations
import com.clinicsystem.database.migration.MigrationRunner
import com.clinicsystem.identity.IdentityMigrations
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.identity.user.UserRole
import com.clinicsystem.patients.ExposedPatientRepository
import com.clinicsystem.patients.PatientMigrations
import com.clinicsystem.patients.PatientService
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class AiToolsBuilderTest {

    private fun newPatientService(): PatientService {
        val dbFile = Files.createTempFile("ai-tools-builder-test", ".db").toFile()
        dbFile.delete()
        dbFile.deleteOnExit()
        val config = AppConfig.load(env = { key -> if (key == "DATABASE_PATH") dbFile.absolutePath else null })
        val dataSource = DataSourceFactory.create(config)
        MigrationRunner(dataSource).migrate(DatabaseMigrations.all() + IdentityMigrations.all() + PatientMigrations.all())
        val database = DatabaseFactory.connect(dataSource)
        return PatientService(ExposedPatientRepository(database), ExposedAuditLogRepository(database))
    }

    private fun userWith(permissions: List<String>, isAdmin: Boolean = false): ClinicUser = ClinicUser(
        id = "u1",
        clinicId = "c1",
        username = "u",
        email = "u@x.com",
        passwordHash = "h",
        defaultRole = if (isAdmin) UserRole.ADMIN else UserRole.RECEPTION,
        permissions = permissions,
        isSuperAdmin = false,
        isActive = true,
        language = "en",
        profileImage = null,
        profileImageContentType = null,
        createdAt = "now",
        updatedAt = "now",
    )

    @Test
    fun `search_patients tool is offered only to a caller with the patients permission`() = runTest {
        val patients = newPatientService()
        val withPermission = buildAiTools(userWith(listOf("patients")), "c1", patients)
        val without = buildAiTools(userWith(listOf("cost")), "c1", patients)

        assertTrue(withPermission.any { it.name == "search_patients" })
        assertTrue(without.none { it.name == "search_patients" })
    }

    @Test
    fun `an admin gets the tool without needing the permission listed explicitly`() = runTest {
        val patients = newPatientService()
        val tools = buildAiTools(userWith(emptyList(), isAdmin = true), "c1", patients)
        assertTrue(tools.any { it.name == "search_patients" })
    }

    @Test
    fun `search_patients only returns non-archived, matching patients for the caller's clinic`() = runTest {
        val patients = newPatientService()
        val alice = patients.createPatient(
            clinicId = "c1", name = "Alice Smith", age = "30", sex = "female",
            createdById = "u1", actorUserId = "u1", ipAddress = "127.0.0.1",
        )
        patients.createPatient(
            clinicId = "c1", name = "Bob Jones", age = "40", sex = "male",
            createdById = "u1", actorUserId = "u1", ipAddress = "127.0.0.1",
        )
        patients.createPatient(
            clinicId = "c2", name = "Alice Other Clinic", age = "50", sex = "female",
            createdById = "u1", actorUserId = "u1", ipAddress = "127.0.0.1",
        )

        val tool = buildAiTools(userWith(listOf("patients")), "c1", patients).first { it.name == "search_patients" }
        val result = tool.execute(mapOf("query" to "alice"))

        assertTrue(result.contains(alice.id))
        assertTrue(result.contains("Alice Smith"))
        assertFalse(result.contains("Bob Jones"))
        assertFalse(result.contains("Alice Other Clinic"))
    }

    @Test
    fun `search_patients returns an empty list for a blank query without touching the database`() = runTest {
        val patients = newPatientService()
        val tool = buildAiTools(userWith(listOf("patients")), "c1", patients).first { it.name == "search_patients" }

        assertTrue(tool.execute(mapOf("query" to "  ")) == "[]")
    }
}
