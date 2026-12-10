package com.clinicsystem.identity.user

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

class ExposedClinicUserRepository(private val database: Database) : ClinicUserRepository {

    override suspend fun insert(user: ClinicUser) {
        query {
            ClinicUsersTable.insert {
                it[id] = user.id
                it[clinicId] = user.clinicId
                it[username] = user.username
                it[email] = user.email
                it[passwordHash] = user.passwordHash
                it[defaultRole] = user.defaultRole.name
                it[permissionsCsv] = user.permissions.joinToString(",")
                it[isSuperAdmin] = user.isSuperAdmin
                it[isActive] = user.isActive
                it[language] = user.language
                it[profileImage] = user.profileImage
                it[profileImageContentType] = user.profileImageContentType
                it[createdAt] = user.createdAt
                it[updatedAt] = user.updatedAt
            }
        }
    }

    override suspend fun findById(id: String): ClinicUser? = query {
        ClinicUsersTable.selectAll().where { ClinicUsersTable.id eq id }.map(::toUser).singleOrNull()
    }

    override suspend fun findByEmail(email: String): ClinicUser? = query {
        ClinicUsersTable.selectAll().where { ClinicUsersTable.email eq email }.map(::toUser).singleOrNull()
            // Emails typed on a phone keyboard often arrive capitalised ("Ali@clinic.com");
            // fall back to a case-insensitive match so they still resolve.
            ?: ClinicUsersTable.selectAll().map(::toUser).filter { it.email.equals(email, ignoreCase = true) }.singleOrNull()
    }

    override suspend fun findByUsername(username: String): List<ClinicUser> = query {
        ClinicUsersTable.selectAll().map(::toUser).filter { it.username.trim().equals(username.trim(), ignoreCase = true) }
    }

    override suspend fun listForClinic(clinicId: String): List<ClinicUser> = query {
        ClinicUsersTable.selectAll().where { ClinicUsersTable.clinicId eq clinicId }.map(::toUser)
    }

    override suspend fun update(user: ClinicUser) {
        query {
            ClinicUsersTable.update({ ClinicUsersTable.id eq user.id }) {
                it[username] = user.username
                it[email] = user.email
                it[passwordHash] = user.passwordHash
                it[defaultRole] = user.defaultRole.name
                it[permissionsCsv] = user.permissions.joinToString(",")
                it[isSuperAdmin] = user.isSuperAdmin
                it[isActive] = user.isActive
                it[language] = user.language
                it[profileImage] = user.profileImage
                it[profileImageContentType] = user.profileImageContentType
                it[updatedAt] = user.updatedAt
            }
        }
    }

    override suspend fun count(): Long = query {
        ClinicUsersTable.selectAll().count()
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toUser(row: ResultRow) = ClinicUser(
        id = row[ClinicUsersTable.id],
        clinicId = row[ClinicUsersTable.clinicId],
        username = row[ClinicUsersTable.username],
        email = row[ClinicUsersTable.email],
        passwordHash = row[ClinicUsersTable.passwordHash],
        defaultRole = UserRole.valueOf(row[ClinicUsersTable.defaultRole]),
        permissions = row[ClinicUsersTable.permissionsCsv].split(",").filter { it.isNotBlank() },
        isSuperAdmin = row[ClinicUsersTable.isSuperAdmin],
        isActive = row[ClinicUsersTable.isActive],
        language = row[ClinicUsersTable.language],
        profileImage = row[ClinicUsersTable.profileImage],
        profileImageContentType = row[ClinicUsersTable.profileImageContentType],
        createdAt = row[ClinicUsersTable.createdAt],
        updatedAt = row[ClinicUsersTable.updatedAt],
    )
}
