package com.clinicsystem.identity.roles

import com.clinicsystem.identity.user.UserRole

interface RoleTemplateRepository {
    suspend fun find(clinicId: String, role: UserRole): RoleTemplate?
    suspend fun listForClinic(clinicId: String): List<RoleTemplate>
    suspend fun upsert(template: RoleTemplate)
}
