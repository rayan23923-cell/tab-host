package com.clinicsystem.api

import com.clinicsystem.ai.AiService
import com.clinicsystem.api.plugins.AUTH_RATE_LIMIT
import com.clinicsystem.api.plugins.configureCallLogging
import com.clinicsystem.api.plugins.configureConnectedClientsTracking
import com.clinicsystem.api.plugins.configureErrorHandling
import com.clinicsystem.api.plugins.configureRateLimiting
import com.clinicsystem.api.plugins.configureRequestLimits
import com.clinicsystem.api.plugins.configureSerialization
import com.clinicsystem.api.plugins.configureWebSockets
import com.clinicsystem.api.routes.aiRoutes
import com.clinicsystem.api.routes.smsRoutes
import com.clinicsystem.api.routes.printRoutes
import com.clinicsystem.api.routes.cameraRoutes
import com.clinicsystem.api.camera.CameraDiagnostics
import com.clinicsystem.api.camera.CameraService
import com.clinicsystem.api.printing.PrintCenter
import com.clinicsystem.api.printing.PrintService
import com.clinicsystem.core.printing.PrinterTransport
import com.clinicsystem.core.printing.PdfRasterizer
import com.clinicsystem.api.routes.apiV1Routes
import com.clinicsystem.api.routes.messagingRoutes
import com.clinicsystem.api.routes.realtimeRoutes
import com.clinicsystem.api.routes.appointmentRoutes
import com.clinicsystem.api.routes.auditLogRoutes
import com.clinicsystem.api.routes.authRoutes
import com.clinicsystem.api.routes.clinicRoutes
import com.clinicsystem.api.routes.clinicUserRoutes
import com.clinicsystem.api.routes.userProfileImageRoutes
import com.clinicsystem.api.routes.pharmacyDrugImageRoutes
import com.clinicsystem.api.routes.cosmeticSessionFileRoutes
import com.clinicsystem.api.routes.roleRoutes
import com.clinicsystem.api.routes.healthRoutes
import com.clinicsystem.api.routes.patientFileRoutes
import com.clinicsystem.api.routes.patientRoutes
import com.clinicsystem.api.routes.financeRoutes
import com.clinicsystem.api.routes.prescriptionRoutes
import com.clinicsystem.api.routes.laboratoryRoutes
import com.clinicsystem.api.routes.conditionsRoutes
import com.clinicsystem.api.routes.notesRoutes
import com.clinicsystem.api.routes.cosmeticRoutes
import com.clinicsystem.api.routes.pharmacyRoutes
import com.clinicsystem.api.routes.pharmacyStockRoutes
import com.clinicsystem.api.routes.pharmacyInvoiceImportRoutes
import com.clinicsystem.api.routes.pharmacyCustomerRoutes
import com.clinicsystem.api.routes.pharmacyAccountRoutes
import com.clinicsystem.api.routes.queueRoutes
import com.clinicsystem.api.routes.queueWindowRoutes
import com.clinicsystem.api.routes.xrayRoutes
import com.clinicsystem.api.routes.httpsSetupRoutes
import com.clinicsystem.api.routes.serverAdminRoutes
import com.clinicsystem.api.license.LicenseManager
import com.clinicsystem.api.control.ServerControlCenter
import com.clinicsystem.api.license.configureLicenseEnforcement
import com.clinicsystem.api.license.licenseRoutes
import com.clinicsystem.api.routes.resolveWebUiSource
import com.clinicsystem.api.routes.webUiRoutes
import com.clinicsystem.api.https.HttpsService
import com.clinicsystem.api.https.LocalHttps
import com.clinicsystem.core.config.AppConfig
import com.clinicsystem.core.sms.NoOpSmsSender
import com.clinicsystem.core.sms.SmsSender
import com.clinicsystem.database.DataSourceFactory
import com.clinicsystem.database.DatabaseFactory
import com.clinicsystem.database.migration.DatabaseMigrations
import com.clinicsystem.database.migration.MigrationRunner
import com.clinicsystem.identity.IdentityMigrations
import com.clinicsystem.identity.auth.AdminBootstrap
import com.clinicsystem.identity.auth.AuthService
import com.clinicsystem.identity.auth.ExposedRefreshTokenRepository
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.clinic.ClinicRepository
import com.clinicsystem.identity.clinic.ExposedClinicRepository
import com.clinicsystem.identity.roles.ExposedRoleTemplateRepository
import com.clinicsystem.identity.roles.RoleTemplateService
import com.clinicsystem.identity.user.ClinicUserRepository
import com.clinicsystem.identity.user.ExposedClinicUserRepository
import com.clinicsystem.identity.user.UserProfileImageService
import com.clinicsystem.identity.user.UserProfileImageStorage
import com.clinicsystem.conditions.ConditionsMigrations
import com.clinicsystem.conditions.ExposedMedicalConditionRepository
import com.clinicsystem.conditions.ExposedOralConditionRepository
import com.clinicsystem.conditions.MedicalConditionService
import com.clinicsystem.conditions.OralConditionService
import com.clinicsystem.notes.ExposedNoteRepository
import com.clinicsystem.notes.ExposedTodoItemRepository
import com.clinicsystem.notes.NoteService
import com.clinicsystem.notes.NotesMigrations
import com.clinicsystem.notes.TodoItemService
import com.clinicsystem.messaging.ExposedMessageRepository
import com.clinicsystem.messaging.MessageService
import com.clinicsystem.messaging.MessagingMigrations
import com.clinicsystem.cosmetic.CosmeticCatalogServiceService
import com.clinicsystem.cosmetic.CosmeticMigrations
import com.clinicsystem.cosmetic.CosmeticPackageService
import com.clinicsystem.cosmetic.CosmeticSessionService
import com.clinicsystem.cosmetic.CosmeticSettingsService
import com.clinicsystem.cosmetic.ExposedCosmeticCatalogServiceRepository
import com.clinicsystem.cosmetic.ExposedCosmeticPackageRepository
import com.clinicsystem.cosmetic.ExposedCosmeticSessionRepository
import com.clinicsystem.cosmetic.ExposedCosmeticSessionFileRepository
import com.clinicsystem.cosmetic.ExposedCosmeticSettingsRepository
import com.clinicsystem.cosmetic.CosmeticSessionFileService
import com.clinicsystem.cosmetic.CosmeticSessionFileStorage
import com.clinicsystem.pharmacy.ExposedPharmacyBoxRepository
import com.clinicsystem.pharmacy.ExposedPharmacyCategoryRepository
import com.clinicsystem.pharmacy.ExposedPharmacyDrugRepository
import com.clinicsystem.pharmacy.ExposedPharmacySupplierRepository
import com.clinicsystem.pharmacy.ExposedPharmacyTransactionRepository
import com.clinicsystem.pharmacy.PharmacyBoxService
import com.clinicsystem.pharmacy.PharmacyCategoryService
import com.clinicsystem.pharmacy.PharmacyDrugImageService
import com.clinicsystem.pharmacy.PharmacyDrugImageStorage
import com.clinicsystem.pharmacy.PharmacyDrugRepository
import com.clinicsystem.pharmacy.PharmacyDrugService
import com.clinicsystem.pharmacy.PharmacyMigrations
import com.clinicsystem.pharmacy.PharmacyStockService
import com.clinicsystem.pharmacy.PharmacySupplierService
import com.clinicsystem.pharmacy.PharmacyTransactionService
import com.clinicsystem.patients.ExposedPatientFileRepository
import com.clinicsystem.patients.ExposedPatientRepository
import com.clinicsystem.patients.PatientFileService
import com.clinicsystem.patients.PatientFileStorage
import com.clinicsystem.patients.PatientMigrations
import com.clinicsystem.patients.PatientService
import com.clinicsystem.finance.CostEntryService
import com.clinicsystem.finance.ExposedCostEntryRepository
import com.clinicsystem.finance.ExposedExpenseEntryRepository
import com.clinicsystem.finance.ExpenseEntryService
import com.clinicsystem.finance.FinanceMigrations
import com.clinicsystem.prescriptions.ExposedPrescriptionRepository
import com.clinicsystem.prescriptions.PrescriptionMigrations
import com.clinicsystem.prescriptions.PrescriptionService
import com.clinicsystem.laboratory.ExposedLabGroupRepository
import com.clinicsystem.laboratory.ExposedLabRequestRepository
import com.clinicsystem.laboratory.ExposedLabTestRepository
import com.clinicsystem.laboratory.LabGroupService
import com.clinicsystem.laboratory.LabRequestService
import com.clinicsystem.laboratory.LabTestService
import com.clinicsystem.laboratory.LaboratoryMigrations
import com.clinicsystem.queue.ExposedQueueEntryRepository
import com.clinicsystem.queue.ExposedQueueWindowRepository
import com.clinicsystem.queue.QueueEntryService
import com.clinicsystem.queue.QueueMigrations
import com.clinicsystem.queue.QueueWindowService
import com.clinicsystem.xray.ExposedXRayRequestRepository
import com.clinicsystem.xray.ExposedXRayTypeRepository
import com.clinicsystem.xray.XRayMigrations
import com.clinicsystem.xray.XRayRequestService
import com.clinicsystem.xray.XRayTypeService
import com.clinicsystem.appointments.AppointmentMigrations
import com.clinicsystem.appointments.AppointmentService
import com.clinicsystem.appointments.ExposedAppointmentRepository
import com.clinicsystem.database.audit.AuditLogRepository
import com.clinicsystem.database.audit.ExposedAuditLogRepository
import io.ktor.server.application.Application
import io.ktor.server.cio.CIO
import io.ktor.server.cio.CIOApplicationEngine
import io.ktor.server.engine.EmbeddedServer
import io.ktor.server.engine.embeddedServer
import io.ktor.server.plugins.ratelimit.rateLimit
import io.ktor.server.routing.routing
import java.time.Duration
import java.time.Instant
import java.util.concurrent.CountDownLatch
import javax.sql.DataSource
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.jetbrains.exposed.v1.jdbc.Database
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("Application")

/** Repeated logins otherwise leave the refresh_tokens table growing forever with dead rows. */
private val REFRESH_TOKEN_CLEANUP_INTERVAL: Duration = Duration.ofHours(24)

/** Everything a caller needs to shut the running server down cleanly. */
class ServerHandle internal constructor(
    private val engine: EmbeddedServer<CIOApplicationEngine, CIOApplicationEngine.Configuration>,
    private val dataSource: DataSource,
    private val localHttps: HttpsService? = null,
) {
    fun stop() {
        localHttps?.stop()
        engine.stop(1000, 2000)
        // A clean connection close lets SQLite checkpoint the -wal file back into the main
        // database file instead of leaving that for next boot.
        (dataSource as? AutoCloseable)?.close()
    }
}

/**
 * Plain JVM entry point: runs the server as a standalone process. This is a completely
 * separate deployable from the tab-host `server/` project in the same repository — see the
 * README for why the two are not merged.
 */
fun main() {
    val config = AppConfig.load()
    val handle = startServer(config)

    // Ktor's CIO engine runs its workers on daemon threads, so the JVM would otherwise exit the
    // instant main() returns. Block the main thread until a shutdown signal arrives.
    val shutdownLatch = CountDownLatch(1)
    Runtime.getRuntime().addShutdownHook(
        Thread {
            logger.info("Shutdown signal received, stopping gracefully")
            handle.stop()
            logger.info("SERVER STOPPED")
            shutdownLatch.countDown()
        },
    )
    shutdownLatch.await()
}

/** Builds the database, runs pending migrations, and starts the Ktor engine (non-blocking).
 * [smsSender] defaults to [NoOpSmsSender] — only a host that actually has SMS-capable hardware
 * (clinic-host, on a device with a SIM) passes a real implementation in.
 * [printerTransports] are the ways this machine reaches printers beyond the network (Windows
 * printers/COM ports, Android Bluetooth/USB); network printing is always available. */
fun startServer(
    config: AppConfig,
    smsSender: SmsSender = NoOpSmsSender,
    printerTransports: List<PrinterTransport> = emptyList(),
    pdfRasterizer: PdfRasterizer? = null,
): ServerHandle {
    logger.info("Starting {} on {}:{}", config.serverName, config.serverHost, config.serverPort)
    validateProductionSafety(config)

    val dataSource = DataSourceFactory.create(config)
    MigrationRunner(dataSource).migrate(
        DatabaseMigrations.all() + IdentityMigrations.all() + PatientMigrations.all() +
            PrescriptionMigrations.all() + FinanceMigrations.all() + QueueMigrations.all() +
            LaboratoryMigrations.all() + XRayMigrations.all() + PharmacyMigrations.all() +
            ConditionsMigrations.all() + NotesMigrations.all() + CosmeticMigrations.all() +
            AppointmentMigrations.all() + MessagingMigrations.all(),
    )
    logger.info("DATABASE_CONNECTED")

    val database = DatabaseFactory.connect(dataSource)
    val clinics = ExposedClinicRepository(database)
    val clinicUsers = ExposedClinicUserRepository(database)
    runBlocking { AdminBootstrap.ensureAdminExists(clinics, clinicUsers, config.adminBootstrapEmail, config.adminBootstrapPassword) }

    val dataDir = java.io.File(config.databasePath).absoluteFile.parentFile ?: java.io.File(".")
    val printService = PrintService(dataDir, printerTransports, pdfRasterizer)
    PrintCenter.service = printService

    val engine = embeddedServer(CIO, host = config.serverHost, port = config.serverPort) {
        module(dataSource, database, config, clinics, clinicUsers, smsSender, printService)
    }
    engine.start(wait = false)
    logger.info("SERVER_STARTED")
    // HTTPS (DuckDNS + Let's Encrypt, or the offline local CA), when configured; never allowed to stop the plain server from running.
    val localHttps = runCatching { LocalHttps.startIfConfigured(config) }
        .onFailure { logger.warn("HTTPS could not start: {}", it.message) }
        .getOrNull()
    return ServerHandle(engine, dataSource, localHttps)
}

/** Fails fast rather than serving traffic with defaults nobody meant to keep. */
internal fun validateProductionSafety(config: AppConfig) {
    if (!config.isProduction) return

    val insecureDefaults = buildList {
        if (config.jwtSecret == AppConfig.DEFAULT_DEV_JWT_SECRET) add("JWT_SECRET")
        if (config.adminBootstrapPassword == AppConfig.DEFAULT_DEV_ADMIN_PASSWORD) add("ADMIN_BOOTSTRAP_PASSWORD")
    }
    check(insecureDefaults.isEmpty()) {
        "Refusing to start with ENVIRONMENT=${config.environment}: " +
            "${insecureDefaults.joinToString()} must be set explicitly outside development."
    }
}

fun Application.module(
    dataSource: DataSource,
    database: Database,
    config: AppConfig,
    clinics: ClinicRepository,
    clinicUsers: ClinicUserRepository,
    smsSender: SmsSender = NoOpSmsSender,
    printService: PrintService = PrintService(
        java.io.File(config.databasePath).absoluteFile.parentFile ?: java.io.File("."),
        emptyList(),
    ),
    cameraService: CameraService = CameraService(
        java.io.File(config.databasePath).absoluteFile.parentFile ?: java.io.File("."),
    ),
    license: LicenseManager? = null,
) {
    val licenseManager = license ?: LicenseManager.create(
        config.databasePath,
        dataSource,
        runCatching { ServerControlCenter.host?.machineFingerprint() }.getOrNull(),
    )
    val refreshTokens = ExposedRefreshTokenRepository(database)
    val jwtService = JwtService(config.jwtSecret)
    val authService = AuthService(clinicUsers, refreshTokens, jwtService, config)

    // Runs once immediately (covers startup) and then every REFRESH_TOKEN_CLEANUP_INTERVAL.
    // Application's coroutineContext is cancelled by Ktor when the engine stops, so this loop
    // needs no explicit shutdown wiring.
    launch {
        while (isActive) {
            runCatching { refreshTokens.deleteExpiredAndRevoked(Instant.now().toString()) }
                .onFailure { logger.warn("Refresh token cleanup failed", it) }
            delay(REFRESH_TOKEN_CLEANUP_INTERVAL.toMillis())
        }
    }
    val auditLogRepository: AuditLogRepository = ExposedAuditLogRepository(database)
    val patientService = PatientService(ExposedPatientRepository(database), auditLogRepository)
    val patientFileService = PatientFileService(ExposedPatientFileRepository(database), PatientFileStorage(java.io.File(config.uploadsPath)))
    val prescriptionService = PrescriptionService(ExposedPrescriptionRepository(database))
    val costEntryService = CostEntryService(ExposedCostEntryRepository(database))
    val expenseEntryService = ExpenseEntryService(ExposedExpenseEntryRepository(database))
    val queueEntryRepository = ExposedQueueEntryRepository(database)
    val queueEntryService = QueueEntryService(queueEntryRepository)
    val queueWindowService = QueueWindowService(ExposedQueueWindowRepository(database), queueEntryRepository)
    val labTestService = LabTestService(ExposedLabTestRepository(database))
    val labGroupService = LabGroupService(ExposedLabGroupRepository(database))
    val labRequestService = LabRequestService(ExposedLabRequestRepository(database))
    val xrayTypeService = XRayTypeService(ExposedXRayTypeRepository(database))
    val xrayRequestService = XRayRequestService(ExposedXRayRequestRepository(database))
    val pharmacyDrugRepository: PharmacyDrugRepository = ExposedPharmacyDrugRepository(database)
    val pharmacyDrugService = PharmacyDrugService(pharmacyDrugRepository)
    val pharmacyDrugImageService = PharmacyDrugImageService(pharmacyDrugRepository, PharmacyDrugImageStorage(java.io.File(config.uploadsPath)))
    val pharmacyTransactionService = PharmacyTransactionService(ExposedPharmacyTransactionRepository(database))
    val pharmacySupplierService = PharmacySupplierService(ExposedPharmacySupplierRepository(database))
    val pharmacyCategoryService = PharmacyCategoryService(ExposedPharmacyCategoryRepository(database))
    val pharmacyBoxService = PharmacyBoxService(ExposedPharmacyBoxRepository(database))
    val pharmacyStockService = PharmacyStockService(database)
    val pharmacyCustomerService = com.clinicsystem.pharmacy.PharmacyCustomerService(database)
    val pharmacySupplierAccountService = com.clinicsystem.pharmacy.PharmacySupplierAccountService(database)
    val pharmacyShiftService = com.clinicsystem.pharmacy.PharmacyShiftService(database)
    val pharmacySettingsService = com.clinicsystem.pharmacy.PharmacySettingsService(database)
    val medicalConditionService = MedicalConditionService(ExposedMedicalConditionRepository(database))
    val oralConditionService = OralConditionService(ExposedOralConditionRepository(database))
    val noteService = NoteService(ExposedNoteRepository(database))
    val todoItemService = TodoItemService(ExposedTodoItemRepository(database))
    val cosmeticSessionService = CosmeticSessionService(ExposedCosmeticSessionRepository(database))
    val cosmeticPackageService = CosmeticPackageService(ExposedCosmeticPackageRepository(database))
    val cosmeticCatalogServiceService = CosmeticCatalogServiceService(ExposedCosmeticCatalogServiceRepository(database))
    val cosmeticSettingsService = CosmeticSettingsService(ExposedCosmeticSettingsRepository(database))
    val cosmeticSessionFileService = CosmeticSessionFileService(ExposedCosmeticSessionFileRepository(database), CosmeticSessionFileStorage(java.io.File(config.uploadsPath)))
    val roleTemplateService = RoleTemplateService(ExposedRoleTemplateRepository(database))
    val userProfileImageService = UserProfileImageService(clinicUsers, UserProfileImageStorage(java.io.File(config.uploadsPath)))
    val appointmentService = AppointmentService(ExposedAppointmentRepository(database))
    val messageService = MessageService(ExposedMessageRepository(database))
    val aiService = AiService(config)

    configureSerialization()
    configureErrorHandling()
    configureCallLogging()
    configureConnectedClientsTracking()
    configureRequestLimits(config.maxRequestBodyBytes, config.maxUploadBytes)
    configureRateLimiting(config.authRateLimitPerMinute)
    configureWebSockets()
    // The server licence: trial, activation from the licensing portal, and stop/start from there.
    configureLicenseEnforcement(licenseManager)

    routing {
        healthRoutes(dataSource, config)
        apiV1Routes()
        licenseRoutes(licenseManager, clinicUsers, jwtService)
        rateLimit(AUTH_RATE_LIMIT) {
            authRoutes(authService, jwtService)
        }
        clinicRoutes(clinics, clinicUsers, jwtService)
        clinicUserRoutes(clinicUsers, jwtService)
        userProfileImageRoutes(userProfileImageService, clinicUsers, jwtService)
        roleRoutes(roleTemplateService, clinicUsers, jwtService)
        patientRoutes(patientService, clinicUsers, jwtService)
        auditLogRoutes(auditLogRepository, clinicUsers, jwtService)
        patientFileRoutes(patientFileService, clinicUsers, jwtService)
        prescriptionRoutes(prescriptionService, clinicUsers, jwtService)
        appointmentRoutes(appointmentService, clinicUsers, jwtService)
        financeRoutes(costEntryService, expenseEntryService, clinicUsers, jwtService)
        queueRoutes(queueEntryService, clinicUsers, jwtService)
        queueWindowRoutes(queueWindowService, clinicUsers, jwtService)
        laboratoryRoutes(labTestService, labGroupService, labRequestService, clinicUsers, jwtService)
        xrayRoutes(xrayTypeService, xrayRequestService, clinicUsers, jwtService)
        pharmacyRoutes(
            pharmacyDrugService,
            pharmacyTransactionService,
            pharmacySupplierService,
            pharmacyCategoryService,
            pharmacyBoxService,
            pharmacyStockService,
            clinicUsers,
            jwtService,
        )
        pharmacyStockRoutes(pharmacyDrugService, pharmacyStockService, clinicUsers, jwtService)
        pharmacyInvoiceImportRoutes(pharmacyDrugService, pharmacySupplierService, pharmacyTransactionService, pharmacyStockService, clinicUsers, jwtService)
        pharmacyCustomerRoutes(pharmacyCustomerService, clinicUsers, jwtService)
        pharmacyAccountRoutes(pharmacySupplierAccountService, pharmacyShiftService, pharmacySettingsService, clinicUsers, jwtService)
        pharmacyDrugImageRoutes(pharmacyDrugImageService, clinicUsers, jwtService)
        conditionsRoutes(medicalConditionService, oralConditionService, clinicUsers, jwtService)
        notesRoutes(noteService, todoItemService, clinicUsers, jwtService)
        cosmeticRoutes(
            cosmeticSessionService,
            cosmeticPackageService,
            cosmeticCatalogServiceService,
            cosmeticSettingsService,
            clinicUsers,
            jwtService,
        )
        cosmeticSessionFileRoutes(cosmeticSessionFileService, clinicUsers, jwtService)
        messagingRoutes(messageService, clinicUsers, jwtService)
        aiRoutes(aiService, clinicUsers, jwtService, patientService)
        smsRoutes(smsSender, clinicUsers, jwtService)
        printRoutes(printService, clinicUsers, jwtService)
        cameraRoutes(cameraService, CameraDiagnostics(cameraService), clinicUsers, jwtService)
        realtimeRoutes(clinicUsers, jwtService)
        // Server settings page for the host program (Android app / Windows panel), behind the server password.
        serverAdminRoutes(license = { licenseManager })
        // One-time device setup for the offline HTTPS mode (404 when it is off).
        httpsSetupRoutes()
        // Last and lowest-priority: the browser version of the app at "/", when one is available.
        resolveWebUiSource(config.webUiPath)?.let { webUiRoutes(it) }
    }
}
