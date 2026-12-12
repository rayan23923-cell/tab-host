package com.clinicsystem.api

import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.database.DataSourceFactory
import com.clinicsystem.database.DatabaseFactory
import com.clinicsystem.database.migration.DatabaseMigrations
import com.clinicsystem.database.migration.MigrationRunner
import com.clinicsystem.identity.IdentityMigrations
import com.clinicsystem.identity.auth.AdminBootstrap
import com.clinicsystem.identity.clinic.ExposedClinicRepository
import com.clinicsystem.identity.user.ExposedClinicUserRepository
import com.clinicsystem.patients.PatientMigrations
import com.clinicsystem.finance.FinanceMigrations
import com.clinicsystem.laboratory.LaboratoryMigrations
import com.clinicsystem.conditions.ConditionsMigrations
import com.clinicsystem.notes.NotesMigrations
import com.clinicsystem.messaging.MessagingMigrations
import com.clinicsystem.cosmetic.CosmeticMigrations
import com.clinicsystem.pharmacy.PharmacyMigrations
import com.clinicsystem.queue.QueueMigrations
import com.clinicsystem.xray.XRayMigrations
import com.clinicsystem.prescriptions.PrescriptionMigrations
import com.clinicsystem.appointments.AppointmentMigrations
import com.clinicsystem.core.sms.NoOpSmsSender
import com.clinicsystem.core.sms.SmsSender
import io.ktor.server.testing.ApplicationTestBuilder
import java.io.File
import java.nio.file.Files
import kotlinx.coroutines.runBlocking

/** Shared plumbing for API integration tests: a fresh SQLite file DB, every migration
 * applied, the default clinic + super-admin bootstrapped, and the real [module] wired
 * into the test engine. */
object TestSupport {
    const val ADMIN_EMAIL = "admin@clinic.local"
    const val ADMIN_PASSWORD = AppConfig.DEFAULT_DEV_ADMIN_PASSWORD

    fun newTempDbFile(): File {
        val file = Files.createTempFile("clinicsystem-api-test", ".db").toFile()
        file.delete()
        file.deleteOnExit()
        return file
    }

    fun ApplicationTestBuilder.installTestApp(
        dbFile: File,
        extraEnv: Map<String, String> = emptyMap(),
        smsSender: SmsSender = NoOpSmsSender,
        license: ((javax.sql.DataSource) -> com.clinicsystem.api.license.LicenseManager)? = null,
    ): AppConfig {
        val uploadsDir = Files.createTempDirectory("clinicsystem-api-test-uploads").toFile()
        uploadsDir.deleteOnExit()
        val config = AppConfig.load(
            env = { key ->
                when (key) {
                    "DATABASE_PATH" -> dbFile.absolutePath
                    "UPLOADS_PATH" -> uploadsDir.absolutePath
                    else -> extraEnv[key]
                }
            },
        )
        val dataSource = DataSourceFactory.create(config)
        MigrationRunner(dataSource).migrate(
            DatabaseMigrations.all() + IdentityMigrations.all() + PatientMigrations.all() +
                PrescriptionMigrations.all() + FinanceMigrations.all() + QueueMigrations.all() +
                LaboratoryMigrations.all() + XRayMigrations.all() + PharmacyMigrations.all() +
                ConditionsMigrations.all() + NotesMigrations.all() + CosmeticMigrations.all() +
                AppointmentMigrations.all() + MessagingMigrations.all(),
        )

        val database = DatabaseFactory.connect(dataSource)
        val clinics = ExposedClinicRepository(database)
        val clinicUsers = ExposedClinicUserRepository(database)
        runBlocking { AdminBootstrap.ensureAdminExists(clinics, clinicUsers, config.adminBootstrapEmail, config.adminBootstrapPassword) }

        val licenseManager = license?.invoke(dataSource)
        application { module(dataSource, database, config, clinics, clinicUsers, smsSender, license = licenseManager) }
        return config
    }
}
