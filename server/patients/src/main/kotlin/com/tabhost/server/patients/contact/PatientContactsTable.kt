package com.tabhost.server.patients.contact

import com.tabhost.server.patients.patient.PatientsTable
import org.jetbrains.exposed.v1.core.Table

object PatientContactsTable : Table("patient_contacts") {
    val patientId = reference("patient_id", PatientsTable.id)
    val phone = varchar("phone", 32)
    val email = varchar("email", 255)
    val address = varchar("address", 500)
    val emergencyContactName = varchar("emergency_contact_name", 255)
    val emergencyContactPhone = varchar("emergency_contact_phone", 32)

    override val primaryKey = PrimaryKey(patientId)
}
