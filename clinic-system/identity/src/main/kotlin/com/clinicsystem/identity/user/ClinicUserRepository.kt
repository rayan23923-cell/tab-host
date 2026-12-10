package com.clinicsystem.identity.user

interface ClinicUserRepository {
    suspend fun insert(user: ClinicUser)
    suspend fun findById(id: String): ClinicUser?
    suspend fun findByEmail(email: String): ClinicUser?
    /** Case-insensitive; returns every match so callers can tell a unique name from a shared one. */
    suspend fun findByUsername(username: String): List<ClinicUser>
    suspend fun listForClinic(clinicId: String): List<ClinicUser>
    suspend fun update(user: ClinicUser)
    suspend fun count(): Long
}
