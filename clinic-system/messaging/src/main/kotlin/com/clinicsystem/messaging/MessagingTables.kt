package com.clinicsystem.messaging

import org.jetbrains.exposed.v1.core.Table

object MessagesTable : Table("messages") {
    val id = varchar("id", 36)
    val clinicId = varchar("clinic_id", 36)
    val senderId = varchar("sender_id", 36)
    val senderName = varchar("sender_name", 255)
    val recipientId = varchar("recipient_id", 36).nullable()
    val body = text("body")
    val createdAt = varchar("created_at", 64)
    val readAt = varchar("read_at", 64).nullable()

    override val primaryKey = PrimaryKey(id)
}
