package com.tabhost.server.patients

import com.tabhost.server.core.error.AppException
import com.tabhost.server.database.audit.ExposedAuditLogRepository
import com.tabhost.server.patients.patient.ExposedPatientRepository
import com.tabhost.server.patients.patient.Gender
import com.tabhost.server.patients.safety.ExposedHealthSafetyCheckRepository
import com.tabhost.server.patients.safety.HealthSafetyResult
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class HealthSafetyServiceTest {

    @Test
    fun `performing a check requires an existing patient`() = runTest {
        val db = PatientsTestSupport.freshDatabase()
        val service = HealthSafetyService(
            ExposedPatientRepository(db),
            ExposedHealthSafetyCheckRepository(db),
            ExposedAuditLogRepository(db),
        )

        assertFailsWith<AppException.NotFound> {
            service.performCheck("nope", HealthSafetyResult.PASS, "", emptyList(), "admin", "1.1.1.1")
        }
    }

    @Test
    fun `a passed check is recorded and retrievable and audited`() = runTest {
        val db = PatientsTestSupport.freshDatabase()
        val patients = ExposedPatientRepository(db)
        patients.insert(com.tabhost.server.patients.patient.Patient("p1", "A", "1990-01-01", Gender.MALE, "", true, "t", "t"))
        val auditLog = ExposedAuditLogRepository(db)
        val service = HealthSafetyService(patients, ExposedHealthSafetyCheckRepository(db), auditLog)

        val check = service.performCheck(
            "p1",
            HealthSafetyResult.CONDITIONAL,
            "Check BP before starting",
            listOf("hypertension"),
            "dr.smith",
            "192.168.1.5",
        )

        assertEquals(1, service.listChecks("p1").size)
        assertEquals(check, service.listChecks("p1").single())

        val audited = auditLog.findForEntity("patient", "p1")
        assertEquals(1, audited.size)
        assertEquals("HEALTH_SAFETY_CHECK_CREATED", audited.single().action)
        assertEquals("dr.smith", audited.single().userId)
    }
}
