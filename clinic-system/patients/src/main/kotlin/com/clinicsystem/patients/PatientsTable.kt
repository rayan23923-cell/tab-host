package com.clinicsystem.patients

import org.jetbrains.exposed.v1.core.Table

object PatientsTable : Table("patients") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val name = varchar("name", 255)
    val age = varchar("age", 32).default("")
    val sex = varchar("sex", 32).default("")
    val phone = varchar("phone", 64).default("")
    val address = varchar("address", 500).default("")
    val email = varchar("email", 255).default("")
    val medicalHistory = text("medical_history").default("")
    val allergies = text("allergies").default("")
    val currentMedications = text("current_medications").default("")
    val chiefComplaint = text("chief_complaint").default("")
    val diagnosis = text("diagnosis").default("")
    val additionalExamNotes = text("additional_exam_notes").default("")
    val maritalStatus = varchar("marital_status", 32).default("Single")
    val isPregnant = bool("is_pregnant").default(false)
    val occupation = varchar("occupation", 255).default("")
    val referralDoctor = varchar("referral_doctor", 255).default("")
    val drugSensitivity = text("drug_sensitivity").default("")
    val appointmentDoctor = varchar("appointment_doctor", 255).default("")
    val appointmentDoctorId = varchar("appointment_doctor_id", 36).nullable()
    val appointmentStatus = varchar("appointment_status", 32).default("pending")
    val appointmentNotes = text("appointment_notes").default("")
    val appointmentRoom = varchar("appointment_room", 64).nullable()
    val isArchived = bool("is_archived").default(false)
    val createdById = varchar("created_by_id", 36).nullable()
    /** Comma-joined doctor ids — always simple UUIDs, so no escaping/JSON needed (see
     * [encodeDoctorIds]/[decodeDoctorIds] in ExposedPatientRepository). */
    val sharedWithDoctorIds = text("shared_with_doctor_ids").default("")
    val nextVisit = varchar("next_visit", 64).nullable()
    val nextVisitEnd = varchar("next_visit_end", 64).nullable()
    val clinicalDataJson = text("clinical_data_json").default("{}")
    val createdAt = varchar("created_at", 64)
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(id)
}
