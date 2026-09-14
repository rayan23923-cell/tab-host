package com.clinicsystem.messaging

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.jetbrains.exposed.v1.core.ResultRow
import org.jetbrains.exposed.v1.core.SortOrder
import org.jetbrains.exposed.v1.core.and
import org.jetbrains.exposed.v1.core.eq
import org.jetbrains.exposed.v1.core.isNull
import org.jetbrains.exposed.v1.core.or
import org.jetbrains.exposed.v1.jdbc.Database
import org.jetbrains.exposed.v1.jdbc.deleteWhere
import org.jetbrains.exposed.v1.jdbc.insert
import org.jetbrains.exposed.v1.jdbc.selectAll
import org.jetbrains.exposed.v1.jdbc.transactions.suspendTransaction
import org.jetbrains.exposed.v1.jdbc.update

private suspend fun <T> query(database: Database, block: () -> T): T =
    withContext(Dispatchers.IO) { suspendTransaction(db = database) { block() } }

class ExposedMessageRepository(private val database: Database) : MessageRepository {
    override suspend fun insert(message: Message) {
        query(database) {
            MessagesTable.insert {
                it[id] = message.id
                it[clinicId] = message.clinicId
                it[senderId] = message.senderId
                it[senderName] = message.senderName
                it[recipientId] = message.recipientId
                it[body] = message.body
                it[createdAt] = message.createdAt
                it[readAt] = message.readAt
            }
        }
    }

    override suspend fun findById(id: String): Message? = query(database) {
        MessagesTable.selectAll().where { MessagesTable.id eq id }.map(::toMessage).singleOrNull()
    }

    override suspend fun listVisibleTo(clinicId: String, userId: String): List<Message> = query(database) {
        MessagesTable.selectAll()
            .where {
                (MessagesTable.clinicId eq clinicId) and (
                    (MessagesTable.recipientId.isNull()) or
                        (MessagesTable.senderId eq userId) or
                        (MessagesTable.recipientId eq userId)
                    )
            }
            .orderBy(MessagesTable.createdAt, SortOrder.ASC)
            .map(::toMessage)
    }

    override suspend fun markRead(id: String, readAt: String) {
        query(database) {
            MessagesTable.update({ MessagesTable.id eq id }) {
                it[MessagesTable.readAt] = readAt
            }
        }
    }

    override suspend fun updateBody(id: String, body: String) {
        query(database) {
            MessagesTable.update({ MessagesTable.id eq id }) {
                it[MessagesTable.body] = body
            }
        }
    }

    override suspend fun delete(id: String) {
        query(database) { MessagesTable.deleteWhere { MessagesTable.id eq id } }
    }

    private fun toMessage(row: ResultRow) = Message(
        id = row[MessagesTable.id],
        clinicId = row[MessagesTable.clinicId],
        senderId = row[MessagesTable.senderId],
        senderName = row[MessagesTable.senderName],
        recipientId = row[MessagesTable.recipientId],
        body = row[MessagesTable.body],
        createdAt = row[MessagesTable.createdAt],
        readAt = row[MessagesTable.readAt],
    )
}
