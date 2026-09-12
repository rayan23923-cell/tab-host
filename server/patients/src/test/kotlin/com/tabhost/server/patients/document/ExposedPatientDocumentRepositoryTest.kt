package com.tabhost.server.patients.document

import com.tabhost.server.patients.PatientsTestSupport
import com.tabhost.server.patients.patient.ExposedPatientRepository
import com.tabhost.server.patients.patient.Gender
import com.tabhost.server.patients.patient.Patient
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlinx.coroutines.test.runTest

class ExposedPatientDocumentRepositoryTest {

    @Test
    fun `records document metadata and finds it by id and patient`() = runTest {
        val db = PatientsTestSupport.freshDatabase()
        ExposedPatientRepository(db).insert(Patient("p1", "A", "1990-01-01", Gender.MALE, "", true, "t", "t"))
        val repository = ExposedPatientDocumentRepository(db)

        repository.insert(
            PatientDocument("d1", "p1", "xray.png", "image/png", 1234L, "/tmp/d1", "u1", "2026-01-01T00:00:00Z"),
        )

        assertEquals("xray.png", repository.findById("d1")?.fileName)
        assertEquals(1, repository.listForPatient("p1").size)
    }
}
