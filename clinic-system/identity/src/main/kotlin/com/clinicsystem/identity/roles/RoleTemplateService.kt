package com.clinicsystem.identity.roles

import com.clinicsystem.identity.user.UserRole

class RoleTemplateService(private val templates: RoleTemplateRepository) {
    suspend fun getTemplate(clinicId: String, role: UserRole): RoleTemplate? = templates.find(clinicId, role)

    suspend fun listTemplates(clinicId: String): List<RoleTemplate> = templates.listForClinic(clinicId)

    suspend fun upsertTemplate(clinicId: String, role: UserRole, permissions: List<String>): RoleTemplate {
        val template = RoleTemplate(clinicId = clinicId, role = role, permissions = permissions)
        templates.upsert(template)
        return template
    }
}
