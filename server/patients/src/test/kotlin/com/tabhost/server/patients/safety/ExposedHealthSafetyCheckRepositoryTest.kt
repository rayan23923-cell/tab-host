package com.tabhost.server.patients.safety

import com.tabhost.server.patients.PatientsTestSupport
import com.tabhost.server.patients.patient.ExposedPatientRepository
import com.tabhost.server.patients.patient.Gender
import com.tabhost.server.patients.patient.Patient
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.test.runTest

class ExposedHealthSafetyCheckRepositoryTest {

    @Test
    fun `records a check with medical flags and reads them back`() = runTest {
        val db = PatientsTestSupport.freshDatabase()
        ExposedPatientRepository(db).insert(Patient("p1", "A", "1990-01-01", Gender.MALE, "", true, "t", "t"))
        val repository = ExposedHealthSafetyCheckRepository(db)

        repository.insert(
            HealthSafetyCheck(
                id = "h1",
                patientId = "p1",
                checkDate = "2026-01-01T00:00:00Z",
                result = HealthSafetyResult.CONDITIONAL,
                checkedByUserId = "u1",
                notes = "Monitor blood pressure",
                medicalFlags = listOf("hypertension", "anticoagulants"),
                createdAt = "2026-01-01T00:00:00Z",
            ),
        )

        val checks = repository.listForPatient("p1")
        assertEquals(1, checks.size)
        assertEquals(HealthSafetyResult.CONDITIONAL, checks.single().result)
        assertEquals(listOf("hypertension", "anticoagulants"), checks.single().medicalFlags)
    }
}
