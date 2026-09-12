package com.tabhost.server.patients.safety

enum class HealthSafetyResult { PASS, FAIL, CONDITIONAL }

/**
 * The gate a patient must pass before a procedure. [medicalFlags] is a simple comma-separated
 * list of tags (e.g. "diabetes,anticoagulants") — free-form enough to grow without a schema
 * change, structured enough for a client to render as chips.
 */
data class HealthSafetyCheck(
    val id: String,
    val patientId: String,
    val checkDate: String,
    val result: HealthSafetyResult,
    val checkedByUserId: String,
    val notes: String,
    val medicalFlags: List<String>,
    val createdAt: String,
)
