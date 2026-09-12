package com.tabhost.server.patients.medical

import com.tabhost.server.patients.PatientsTestSupport
import com.tabhost.server.patients.patient.ExposedPatientRepository
import com.tabhost.server.patients.patient.Gender
import com.tabhost.server.patients.patient.Patient
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.test.runTest

class MedicalRepositoriesTest {

    @Test
    fun `records medical history newest first`() = runTest {
        val db = PatientsTestSupport.freshDatabase()
        ExposedPatientRepository(db).insert(Patient("p1", "A", "1990-01-01", Gender.MALE, "", true, "t", "t"))
        val repository = ExposedMedicalHistoryRepository(db)

        repository.insert(MedicalHistoryEntry("m1", "p1", "Hypertension", "2020-01-01", "", "2026-01-01T00:00:00Z"))
        repository.insert(MedicalHistoryEntry("m2", "p1", "Diabetes", "2021-01-01", "", "2026-01-02T00:00:00Z"))

        val entries = repository.listForPatient("p1")
        assertEquals(listOf("Diabetes", "Hypertension"), entries.map { it.diagnosis })
    }

    @Test
    fun `records allergies with severity`() = runTest {
        val db = PatientsTestSupport.freshDatabase()
        ExposedPatientRepository(db).insert(Patient("p1", "A", "1990-01-01", Gender.MALE, "", true, "t", "t"))
        val repository = ExposedAllergyRepository(db)

        repository.insert(AllergyEntry("a1", "p1", "Penicillin", AllergySeverity.SEVERE, "Anaphylaxis", "2026-01-01T00:00:00Z"))

        val entries = repository.listForPatient("p1")
        assertEquals(1, entries.size)
        assertEquals(AllergySeverity.SEVERE, entries.single().severity)
    }
}
