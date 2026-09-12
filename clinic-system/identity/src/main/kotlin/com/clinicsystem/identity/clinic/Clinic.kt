package com.clinicsystem.identity.clinic

/**
 * A tenant: every [com.clinicsystem.identity.user.ClinicUser] and every patient record belongs
 * to exactly one clinic. Unlike the original Flutter/Firestore model, a clinic does not carry
 * its own admin email/password — its admin is simply the first
 * [com.clinicsystem.identity.user.ClinicUser] created for it with role `ADMIN`, so credentials
 * live in exactly one place.
 */
data class Clinic(
    val id: String,
    val name: String,
    val isActive: Boolean,
    val address: String,
    val phone: String,
    /** Opaque JSON object for clinic-level settings the API doesn't need to interpret. */
    val settingsJson: String,
    val createdAt: String,
)
