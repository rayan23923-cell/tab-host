package com.tabhost.server.api

import com.tabhost.server.core.config.AppConfig
import com.tabhost.server.database.DataSourceFactory
import com.tabhost.server.database.DatabaseFactory
import com.tabhost.server.database.migration.DatabaseMigrations
import com.tabhost.server.database.migration.MigrationRunner
import com.tabhost.server.identity.IdentityMigrations
import com.tabhost.server.identity.auth.AdminBootstrap
import com.tabhost.server.identity.rbac.ExposedRbacRepository
import com.tabhost.server.identity.user.ExposedUserRepository
import com.tabhost.server.patients.PatientMigrations
import io.ktor.server.testing.ApplicationTestBuilder
import java.io.File
import java.nio.file.Files
import kotlinx.coroutines.runBlocking

/** Shared plumbing for API integration tests: a fresh SQLite file DB, every migration
 * applied, the default admin bootstrapped, and the real [module] wired into the test engine. */
object TestSupport {
    const val ADMIN_PASSWORD = AppConfig.DEFAULT_DEV_ADMIN_PASSWORD

    fun newTempDbFile(): File {
        val file = Files.createTempFile("tabhost-api-test", ".db").toFile()
        file.delete()
        file.deleteOnExit()
        return file
    }

    fun newTempDocumentsDir(): File = Files.createTempDirectory("tabhost-api-test-docs").toFile()

    fun ApplicationTestBuilder.installTestApp(dbFile: File, extraEnv: Map<String, String> = emptyMap()): AppConfig {
        val documentsDir = newTempDocumentsDir()
        val config = AppConfig.load(
            env = { key ->
                when (key) {
                    "DATABASE_PATH" -> dbFile.absolutePath
                    "DOCUMENTS_PATH" -> extraEnv[key] ?: documentsDir.absolutePath
                    else -> extraEnv[key]
                }
            },
        )
        val dataSource = DataSourceFactory.create(config)
        MigrationRunner(dataSource).migrate(DatabaseMigrations.all() + IdentityMigrations.all() + PatientMigrations.all())

        val database = DatabaseFactory.connect(dataSource)
        val users = ExposedUserRepository(database)
        val rbac = ExposedRbacRepository(database)
        runBlocking { AdminBootstrap.ensureAdminExists(users, rbac, config.adminBootstrapPassword) }

        application { module(dataSource, database, config, users, rbac) }
        return config
    }
}
