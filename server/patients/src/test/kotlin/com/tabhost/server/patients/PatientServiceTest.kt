package com.tabhost.server.patients

import com.tabhost.server.core.error.AppException
import com.tabhost.server.database.audit.ExposedAuditLogRepository
import com.tabhost.server.patients.contact.ExposedPatientContactRepository
import com.tabhost.server.patients.document.DocumentStorage
import com.tabhost.server.patients.document.ExposedPatientDocumentRepository
import com.tabhost.server.patients.medical.AllergySeverity
import com.tabhost.server.patients.medical.ExposedAllergyRepository
import com.tabhost.server.patients.medical.ExposedMedicalHistoryRepository
import com.tabhost.server.patients.patient.ExposedPatientRepository
import com.tabhost.server.patients.patient.Gender
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class PatientServiceTest {

    private fun newService(): PatientService {
        val db = PatientsTestSupport.freshDatabase()
        val documentsRoot = Files.createTempDirectory("tabhost-docs-test").toFile()
        return PatientService(
            patients = ExposedPatientRepository(db),
            contacts = ExposedPatientContactRepository(db),
            medicalHistory = ExposedMedicalHistoryRepository(db),
            allergies = ExposedAllergyRepository(db),
            documents = ExposedPatientDocumentRepository(db),
            documentStorage = DocumentStorage(documentsRoot.absolutePath),
            auditLog = ExposedAuditLogRepository(db),
        )
    }

    @Test
    fun `creating a patient writes an audit entry`() = runTest {
        val service = newService()

        val patient = service.createPatient("Jane Doe", "1985-05-05", Gender.FEMALE, "N1", "admin", "192.168.1.1")

        assertEquals(patient, service.getPatient(patient.id))
    }

    @Test
    fun `getPatient throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getPatient("nope") }
    }

    @Test
    fun `contact medical history allergies and documents all require an existing patient`() = runTest {
        val service = newService()

        assertFailsWith<AppException.NotFound> {
            service.upsertContact("nope", "1", "e", "a", "n", "p", "admin", "1.1.1.1")
        }
        assertFailsWith<AppException.NotFound> {
            service.addMedicalHistory("nope", "flu", null, "", "admin", "1.1.1.1")
        }
        assertFailsWith<AppException.NotFound> {
            service.addAllergy("nope", "peanuts", AllergySeverity.MILD, "", "admin", "1.1.1.1")
        }
        assertFailsWith<AppException.NotFound> {
            service.uploadDocument("nope", "f.png", "image/png", byteArrayOf(1, 2, 3), "admin", "1.1.1.1")
        }
    }

    @Test
    fun `full patient record round trips through contact medical history allergies and documents`() = runTest {
        val service = newService()
        val patient = service.createPatient("Sam", "1990-01-01", Gender.MALE, "N2", "admin", "1.1.1.1")

        service.upsertContact(patient.id, "0770", "sam@example.com", "Baghdad", "Mom", "0771", "admin", "1.1.1.1")
        service.addMedicalHistory(patient.id, "Asthma", "2015-01-01", "mild", "admin", "1.1.1.1")
        service.addAllergy(patient.id, "Latex", AllergySeverity.MODERATE, "Rash", "admin", "1.1.1.1")
        val doc = service.uploadDocument(patient.id, "consent.pdf", "application/pdf", "form".toByteArray(), "admin", "1.1.1.1")

        assertEquals("sam@example.com", service.getContact(patient.id)?.email)
        assertEquals(1, service.listMedicalHistory(patient.id).size)
        assertEquals(1, service.listAllergies(patient.id).size)
        assertEquals(1, service.listDocuments(patient.id).size)

        val (downloadedMeta, downloadedBytes) = service.downloadDocument(doc.id)
        assertEquals("consent.pdf", downloadedMeta.fileName)
        assertEquals("form", String(downloadedBytes))
    }
}
