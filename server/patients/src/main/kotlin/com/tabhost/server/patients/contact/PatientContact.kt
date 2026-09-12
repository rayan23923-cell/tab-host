package com.tabhost.server.patients.contact

data class PatientContact(
    val patientId: String,
    val phone: String,
    val email: String,
    val address: String,
    val emergencyContactName: String,
    val emergencyContactPhone: String,
)
