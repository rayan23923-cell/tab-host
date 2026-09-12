package com.tabhost.host.data

import android.content.Context
import com.tabhost.host.data.entity.ChatMessageEntity
import com.tabhost.host.data.entity.FileEntity
import com.tabhost.host.data.entity.PatientEntity
import com.tabhost.shared.model.Appointment
import com.tabhost.shared.model.ChatMessage
import com.tabhost.shared.model.FileMeta
import com.tabhost.shared.model.Patient
import com.tabhost.host.data.entity.AppointmentEntity
import java.io.File
import java.util.UUID

/** Owns local persistence for the tablet host: DB rows + files on disk. */
class ClinicRepository(private val context: Context, private val db: AppDatabase) {

    private val uploadsDir: File by lazy {
        File(context.filesDir, "uploads").apply { mkdirs() }
    }

    fun observePatients() = db.patientDao().observeAll()
    fun observeAppointments() = db.appointmentDao().observeAll()
    fun observeChat() = db.chatDao().observeAll()
    fun observeFiles() = db.fileDao().observeAll()

    suspend fun allPatients(): List<Patient> = db.patientDao().getAll().map { it.toModel() }
    suspend fun allAppointments(): List<Appointment> = db.appointmentDao().getAll().map { it.toModel() }
    suspend fun allChatMessages(): List<ChatMessage> = db.chatDao().getAll().map { it.toModel() }
    suspend fun allFiles(): List<FileMeta> = db.fileDao().getAll().map { it.toModel() }

    suspend fun upsertPatient(patient: Patient) {
        db.patientDao().upsert(PatientEntity.fromModel(patient))
    }

    suspend fun upsertAppointment(appointment: Appointment) {
        db.appointmentDao().upsert(AppointmentEntity.fromModel(appointment))
    }

    suspend fun addChatMessage(message: ChatMessage) {
        db.chatDao().insert(ChatMessageEntity.fromModel(message))
    }

    /** Stores uploaded bytes on disk and records metadata; returns the resulting [FileMeta]. */
    suspend fun storeFile(fileName: String, mimeType: String, uploadedByDeviceId: String, bytes: ByteArray): FileMeta {
        val id = UUID.randomUUID().toString()
        val target = File(uploadsDir, id)
        target.writeBytes(bytes)
        val entity = FileEntity(
            id = id,
            fileName = fileName,
            sizeBytes = bytes.size.toLong(),
            mimeType = mimeType,
            uploadedByDeviceId = uploadedByDeviceId,
            uploadedAt = System.currentTimeMillis(),
            storagePath = target.absolutePath,
        )
        db.fileDao().insert(entity)
        return entity.toModel()
    }

    suspend fun fileBytesFor(fileId: String): Pair<FileEntity, File>? {
        val entity = db.fileDao().getById(fileId) ?: return null
        val file = File(entity.storagePath)
        if (!file.exists()) return null
        return entity to file
    }
}
