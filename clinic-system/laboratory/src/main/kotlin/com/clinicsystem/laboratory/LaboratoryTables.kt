package com.clinicsystem.laboratory

import org.jetbrains.exposed.v1.core.Table

object LabTestsTable : Table("lab_tests") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val name = varchar("name", 255)
    val department = varchar("department", 128).default("")
    val category = varchar("category", 128).default("")
    val sampleType = varchar("sample_type", 64).default("")
    val unit = varchar("unit", 64).default("")
    val normalRange = varchar("normal_range", 255).default("")
    val price = double("price").default(0.0)
    val inputType = varchar("input_type", 32).default("text")
    val extraJson = text("extra_json").default("{}")

    override val primaryKey = PrimaryKey(id)
}

object LabGroupsTable : Table("lab_groups") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val name = varchar("name", 255)
    val type = varchar("type", 16).default("group")
    val price = double("price").default(0.0)
    val description = text("description").default("")
    val testIdsJson = text("test_ids_json").default("[]")

    override val primaryKey = PrimaryKey(id)
}

object LabRequestsTable : Table("lab_requests") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val patientId = varchar("patient_id", 36)
    val patientName = varchar("patient_name", 255)
    val testIdsJson = text("test_ids_json").default("[]")
    val groupId = varchar("group_id", 36).nullable()
    val groupName = varchar("group_name", 255).nullable()
    val type = varchar("type", 16).default("single")
    val status = varchar("status", 32).default("pending")
    val date = varchar("date", 64)
    val sentToAccountantDate = varchar("sent_to_accountant_date", 64).nullable()
    val technicianNotes = text("technician_notes").nullable()
    val sampleType = varchar("sample_type", 64).nullable()
    val resultsJson = text("results_json").default("{}")
    val totalPrice = double("total_price").default(0.0)
    val basePrice = double("base_price").default(0.0)
    val discount = double("discount").default(0.0)
    val requestedByDoctorId = varchar("requested_by_doctor_id", 36).nullable()
    val requestedByDoctorName = varchar("requested_by_doctor_name", 255).nullable()
    val sentToAccountant = bool("sent_to_accountant").default(false)
    val paymentStatus = varchar("payment_status", 32).default("unpaid")
    val paidAmount = double("paid_amount").default(0.0)
    val createdAt = varchar("created_at", 64)
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(id)
}
