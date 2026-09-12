package com.clinicsystem.xray

import org.jetbrains.exposed.v1.core.Table

object XRayTypesTable : Table("xray_types") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val name = varchar("name", 255)
    val category = varchar("category", 128).default("")
    val modality = varchar("modality", 64).default("")
    val basePrice = double("base_price").default(0.0)
    val reportPrice = double("report_price").default(0.0)
    val extraJson = text("extra_json").default("{}")

    override val primaryKey = PrimaryKey(id)
}

object XRayRequestsTable : Table("xray_requests") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val patientId = varchar("patient_id", 36)
    val patientName = varchar("patient_name", 255)
    val xrayTypeId = varchar("xray_type_id", 36)
    val xrayTypeName = varchar("xray_type_name", 255)
    val category = varchar("category", 128).default("")
    val modality = varchar("modality", 64).default("")
    val side = varchar("side", 32).nullable()
    val teethJson = text("teeth_json").nullable()
    val arch = varchar("arch", 32).nullable()
    val notes = text("notes").default("")
    val status = varchar("status", 32).default("pending")
    val date = varchar("date", 64)
    val sentToAccountantDate = varchar("sent_to_accountant_date", 64).nullable()
    val resultFilePathsJson = text("result_file_paths_json").nullable()
    val technicianNotes = text("technician_notes").nullable()
    val withReport = bool("with_report").default(false)
    val totalPrice = double("total_price").default(0.0)
    val basePrice = double("base_price").default(0.0)
    val discount = double("discount").default(0.0)
    val requestedByDoctorId = varchar("requested_by_doctor_id", 36).nullable()
    val requestedByDoctorName = varchar("requested_by_doctor_name", 255).nullable()
    val isManualSend = bool("is_manual_send").default(false)
    val sentToAccountant = bool("sent_to_accountant").default(false)
    val paymentStatus = varchar("payment_status", 32).default("unpaid")
    val paidAmount = double("paid_amount").default(0.0)
    val manualSendNotes = text("manual_send_notes").nullable()
    val createdAt = varchar("created_at", 64)
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(id)
}
