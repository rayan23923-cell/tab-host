package com.tabhost.server.patients

import com.tabhost.server.core.error.AppException
import com.tabhost.server.core.id.Ids
import com.tabhost.server.database.audit.AuditLog
import com.tabhost.server.database.audit.AuditLogRepository
import com.tabhost.server.patients.contact.PatientContact
import com.tabhost.server.patients.contact.PatientContactRepository
import com.tabhost.server.patients.document.DocumentStorage
import com.tabhost.server.patients.document.PatientDocument
import com.tabhost.server.patients.document.PatientDocumentRepository
import com.tabhost.server.patients.medical.AllergyEntry
import com.tabhost.server.patients.medical.AllergyRepository
import com.tabhost.server.patients.medical.AllergySeverity
import com.tabhost.server.patients.medical.MedicalHistoryEntry
import com.tabhost.server.patients.medical.MedicalHistoryRepository
import com.tabhost.server.patients.patient.Gender
import com.tabhost.server.patients.patient.Patient
import com.tabhost.server.patients.patient.PatientRepository
import java.time.Instant

/**
 * Patient CRUD plus everything hanging off a patient record (contact, medical history,
 * allergies, documents). Framework-agnostic on purpose — `:api` translates HTTP into these
 * calls. Every mutation writes an audit entry: [actorUserId] and [ipAddress] identify who did
 * it, straight from the caller's authenticated request.
 */
class PatientService(
    private val patients: PatientRepository,
    private val contacts: PatientContactRepository,
    private val medicalHistory: MedicalHistoryRepository,
    private val allergies: AllergyRepository,
    private val documents: PatientDocumentRepository,
    private val documentStorage: DocumentStorage,
    private val auditLog: AuditLogRepository,
) {
    suspend fun createPatient(
        fullName: String,
        dateOfBirth: String,
        gender: Gender,
        nationalId: String,
        actorUserId: String,
        ipAddress: String,
    ): Patient {
        val now = Instant.now().toString()
        val patient = Patient(
            id = Ids.newId(),
            fullName = fullName,
            dateOfBirth = dateOfBirth,
            gender = gender,
            nationalId = nationalId,
            isActive = true,
            createdAt = now,
            updatedAt = now,
        )
        patients.insert(patient)
        audit(actorUserId, ipAddress, "PATIENT_CREATED", "patient", patient.id, null, "fullName=$fullName")
        return patient
    }

    suspend fun getPatient(id: String): Patient = patients.findById(id)
        ?: throw AppException.NotFound(code = "PATIENT_NOT_FOUND", message = "Patient not found")

    suspend fun listPatients(): List<Patient> = patients.listAll()

    suspend fun updatePatient(
        id: String,
        fullName: String,
        dateOfBirth: String,
        gender: Gender,
        nationalId: String,
        isActive: Boolean,
        actorUserId: String,
        ipAddress: String,
    ): Patient {
        val existing = getPatient(id)
        val updated = existing.copy(
            fullName = fullName,
            dateOfBirth = dateOfBirth,
            gender = gender,
            nationalId = nationalId,
            isActive = isActive,
            updatedAt = Instant.now().toString(),
        )
        patients.update(updated)
        audit(actorUserId, ipAddress, "PATIENT_UPDATED", "patient", id, "fullName=${existing.fullName}", "fullName=$fullName")
        return updated
    }

    suspend fun getContact(patientId: String): PatientContact? = contacts.findByPatientId(patientId)

    suspend fun upsertContact(
        patientId: String,
        phone: String,
        email: String,
        address: String,
        emergencyContactName: String,
        emergencyContactPhone: String,
        actorUserId: String,
        ipAddress: String,
    ): PatientContact {
        getPatient(patientId) // 404s if the patient doesn't exist
        val contact = PatientContact(patientId, phone, email, address, emergencyContactName, emergencyContactPhone)
        contacts.upsert(contact)
        audit(actorUserId, ipAddress, "PATIENT_CONTACT_UPDATED", "patient", patientId, null, "phone=$phone")
        return contact
    }

    suspend fun addMedicalHistory(
        patientId: String,
        diagnosis: String,
        diagnosedAt: String?,
        notes: String,
        actorUserId: String,
        ipAddress: String,
    ): MedicalHistoryEntry {
        getPatient(patientId)
        val entry = MedicalHistoryEntry(
            id = Ids.newId(),
            patientId = patientId,
            diagnosis = diagnosis,
            diagnosedAt = diagnosedAt,
            notes = notes,
            recordedAt = Instant.now().toString(),
        )
        medicalHistory.insert(entry)
        audit(actorUserId, ipAddress, "MEDICAL_HISTORY_ADDED", "patient", patientId, null, "diagnosis=$diagnosis")
        return entry
    }

    suspend fun listMedicalHistory(patientId: String): List<MedicalHistoryEntry> {
        getPatient(patientId)
        return medicalHistory.listForPatient(patientId)
    }

    suspend fun addAllergy(
        patientId: String,
        allergen: String,
        severity: AllergySeverity,
        reaction: String,
        actorUserId: String,
        ipAddress: String,
    ): AllergyEntry {
        getPatient(patientId)
        val entry = AllergyEntry(
            id = Ids.newId(),
            patientId = patientId,
            allergen = allergen,
            severity = severity,
            reaction = reaction,
            recordedAt = Instant.now().toString(),
        )
        allergies.insert(entry)
        audit(actorUserId, ipAddress, "ALLERGY_ADDED", "patient", patientId, null, "allergen=$allergen severity=$severity")
        return entry
    }

    suspend fun listAllergies(patientId: String): List<AllergyEntry> {
        getPatient(patientId)
        return allergies.listForPatient(patientId)
    }

    suspend fun uploadDocument(
        patientId: String,
        fileName: String,
        mimeType: String,
        bytes: ByteArray,
        actorUserId: String,
        ipAddress: String,
    ): PatientDocument {
        getPatient(patientId)
        val id = Ids.newId()
        val storagePath = documentStorage.save(id, bytes)
        val document = PatientDocument(
            id = id,
            patientId = patientId,
            fileName = fileName,
            mimeType = mimeType,
            sizeBytes = bytes.size.toLong(),
            storagePath = storagePath,
            uploadedByUserId = actorUserId,
            uploadedAt = Instant.now().toString(),
        )
        documents.insert(document)
        audit(actorUserId, ipAddress, "DOCUMENT_UPLOADED", "patient", patientId, null, "fileName=$fileName")
        return document
    }

    suspend fun listDocuments(patientId: String): List<PatientDocument> {
        getPatient(patientId)
        return documents.listForPatient(patientId)
    }

    suspend fun downloadDocument(documentId: String): Pair<PatientDocument, ByteArray> {
        val document = documents.findById(documentId)
            ?: throw AppException.NotFound(code = "DOCUMENT_NOT_FOUND", message = "Document not found")
        val bytes = documentStorage.read(document.storagePath)
            ?: throw AppException.NotFound(code = "DOCUMENT_NOT_FOUND", message = "Document file is missing")
        return document to bytes
    }

    private suspend fun audit(
        actorUserId: String,
        ipAddress: String,
        action: String,
        entityType: String,
        entityId: String,
        oldValue: String?,
        newValue: String?,
    ) {
        auditLog.record(
            AuditLog(
                id = Ids.newId(),
                userId = actorUserId,
                deviceId = "",
                action = action,
                entityType = entityType,
                entityId = entityId,
                occurredAt = Instant.now().toString(),
                oldValue = oldValue,
                newValue = newValue,
                ipAddress = ipAddress,
            ),
        )
    }
}
