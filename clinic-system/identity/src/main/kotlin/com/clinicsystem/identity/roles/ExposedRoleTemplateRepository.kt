package com.clinicsystem.identity.roles

import com.clinicsystem.identity.user.UserRole
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.and
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

class ExposedRoleTemplateRepository(private val database: Database) : RoleTemplateRepository {
    override suspend fun find(clinicId: String, role: UserRole): RoleTemplate? = query {
        RoleTemplatesTable.selectAll().where {
            (RoleTemplatesTable.clinicId eq clinicId) and (RoleTemplatesTable.role eq role.name)
        }.map(::toTemplate).singleOrNull()
    }

    override suspend fun listForClinic(clinicId: String): List<RoleTemplate> = query {
        RoleTemplatesTable.selectAll().where { RoleTemplatesTable.clinicId eq clinicId }.map(::toTemplate)
    }

    override suspend fun upsert(template: RoleTemplate) {
        query {
            val exists = RoleTemplatesTable.selectAll().where {
                (RoleTemplatesTable.clinicId eq template.clinicId) and (RoleTemplatesTable.role eq template.role.name)
            }.any()
            if (exists) {
                RoleTemplatesTable.update({
                    (RoleTemplatesTable.clinicId eq template.clinicId) and (RoleTemplatesTable.role eq template.role.name)
                }) {
                    it[permissionsCsv] = template.permissions.joinToString(",")
                }
            } else {
                RoleTemplatesTable.insert {
                    it[clinicId] = template.clinicId
                    it[role] = template.role.name
                    it[permissionsCsv] = template.permissions.joinToString(",")
                }
            }
        }
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toTemplate(row: ResultRow) = RoleTemplate(
        clinicId = row[RoleTemplatesTable.clinicId],
        role = UserRole.valueOf(row[RoleTemplatesTable.role]),
        permissions = row[RoleTemplatesTable.permissionsCsv].split(",").filter { it.isNotBlank() },
    )
}
