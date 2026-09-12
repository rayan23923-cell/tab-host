package com.tabhost.server.identity.user

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

class ExposedUserRepository(private val database: Database) : UserRepository {

    override suspend fun findById(id: String): User? = query {
        UsersTable.selectAll().where { UsersTable.id eq id }.map(::toUser).singleOrNull()
    }

    override suspend fun findByUsername(username: String): User? = query {
        UsersTable.selectAll().where { UsersTable.username eq username }.map(::toUser).singleOrNull()
    }

    override suspend fun insert(user: User) {
        query {
            UsersTable.insert {
                it[id] = user.id
                it[username] = user.username
                it[passwordHash] = user.passwordHash
                it[fullName] = user.fullName
                it[isActive] = user.isActive
                it[createdAt] = user.createdAt
                it[updatedAt] = user.updatedAt
            }
        }
    }

    override suspend fun update(user: User) {
        query {
            UsersTable.update({ UsersTable.id eq user.id }) {
                it[username] = user.username
                it[passwordHash] = user.passwordHash
                it[fullName] = user.fullName
                it[isActive] = user.isActive
                it[updatedAt] = user.updatedAt
            }
        }
    }

    override suspend fun listAll(): List<User> = query {
        UsersTable.selectAll().map(::toUser)
    }

    override suspend fun count(): Long = query {
        UsersTable.selectAll().count()
    }

    private suspend fun <T> query(block: () -> T): T =
        withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

    private fun toUser(row: ResultRow) = User(
        id = row[UsersTable.id],
        username = row[UsersTable.username],
        passwordHash = row[UsersTable.passwordHash],
        fullName = row[UsersTable.fullName],
        isActive = row[UsersTable.isActive],
        createdAt = row[UsersTable.createdAt],
        updatedAt = row[UsersTable.updatedAt],
    )
}
