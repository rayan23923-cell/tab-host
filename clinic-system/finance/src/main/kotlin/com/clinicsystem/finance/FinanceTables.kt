package com.clinicsystem.finance

import org.jetbrains.exposed.v1.core.Table

object CostEntriesTable : Table("cost_entries") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val patientId = varchar("patient_id", 36)
    val serviceName = varchar("service_name", 255)
    val totalAmount = double("total_amount").default(0.0)
    val paidAmount = double("paid_amount").default(0.0)
    val date = varchar("date", 64)
    val department = varchar("department", 128).nullable()
    val doctorId = varchar("doctor_id", 36).nullable()
    val technicianId = varchar("technician_id", 36).nullable()
    val isDevice = bool("is_device").default(false)
    val isMaterial = bool("is_material").default(false)
    val createdAt = varchar("created_at", 64)
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(id)
}

object ExpenseEntriesTable : Table("expense_entries") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val description = varchar("description", 500)
    val amount = double("amount").default(0.0)
    val date = varchar("date", 64)
    val category = varchar("category", 32)
    val paymentMethod = varchar("payment_method", 32).default("cash")
    val notes = text("notes").default("")
    val attachmentPathsJson = text("attachment_paths_json").default("[]")
    val department = varchar("department", 128).nullable()
    val staffId = varchar("staff_id", 36).nullable()
    val createdAt = varchar("created_at", 64)
    val updatedAt = varchar("updated_at", 64)

    override val primaryKey = PrimaryKey(id)
}
