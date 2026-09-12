package com.tabhost.host.data.entity

import androidx.room.Entity
import androidx.room.PrimaryKey
import androidx.room.TypeConverter
import androidx.room.TypeConverters
import com.tabhost.shared.model.Appointment
import com.tabhost.shared.model.AppointmentStatus
import com.tabhost.shared.model.ChatMessage
import com.tabhost.shared.model.FileMeta
import com.tabhost.shared.model.Patient

@Entity(tableName = "patients")
data class PatientEntity(
    @PrimaryKey val id: String,
    val fullName: String,
    val phone: String,
    val dateOfBirth: String,
    val notes: String,
    val updatedAt: Long,
) {
    fun toModel() = Patient(id, fullName, phone, dateOfBirth, notes, updatedAt)

    companion object {
        fun fromModel(p: Patient) =
            PatientEntity(p.id, p.fullName, p.phone, p.dateOfBirth, p.notes, p.updatedAt)
    }
}

class AppointmentStatusConverter {
    @TypeConverter
    fun toStatus(value: String) = AppointmentStatus.valueOf(value)

    @TypeConverter
    fun fromStatus(status: AppointmentStatus) = status.name
}

@Entity(tableName = "appointments")
@TypeConverters(AppointmentStatusConverter::class)
data class AppointmentEntity(
    @PrimaryKey val id: String,
    val patientId: String,
    val title: String,
    val startTimeMillis: Long,
    val durationMinutes: Int,
    val status: AppointmentStatus,
    val notes: String,
    val updatedAt: Long,
) {
    fun toModel() =
        Appointment(id, patientId, title, startTimeMillis, durationMinutes, status, notes, updatedAt)

    companion object {
        fun fromModel(a: Appointment) = AppointmentEntity(
            a.id, a.patientId, a.title, a.startTimeMillis, a.durationMinutes, a.status, a.notes, a.updatedAt,
        )
    }
}

@Entity(tableName = "chat_messages")
data class ChatMessageEntity(
    @PrimaryKey val id: String,
    val senderDeviceId: String,
    val senderName: String,
    val body: String,
    val sentAt: Long,
) {
    fun toModel() = ChatMessage(id, senderDeviceId, senderName, body, sentAt)

    companion object {
        fun fromModel(m: ChatMessage) = ChatMessageEntity(m.id, m.senderDeviceId, m.senderName, m.body, m.sentAt)
    }
}

@Entity(tableName = "files")
data class FileEntity(
    @PrimaryKey val id: String,
    val fileName: String,
    val sizeBytes: Long,
    val mimeType: String,
    val uploadedByDeviceId: String,
    val uploadedAt: Long,
    val storagePath: String,
) {
    fun toModel() = FileMeta(id, fileName, sizeBytes, mimeType, uploadedByDeviceId, uploadedAt)
}
