package com.tabhost.host.data.dao

import androidx.room.Dao
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import androidx.room.Upsert
import com.tabhost.host.data.entity.AppointmentEntity
import com.tabhost.host.data.entity.ChatMessageEntity
import com.tabhost.host.data.entity.FileEntity
import com.tabhost.host.data.entity.PatientEntity
import kotlinx.coroutines.flow.Flow

@Dao
interface PatientDao {
    @Upsert
    suspend fun upsert(patient: PatientEntity)

    @Query("SELECT * FROM patients ORDER BY fullName")
    fun observeAll(): Flow<List<PatientEntity>>

    @Query("SELECT * FROM patients ORDER BY fullName")
    suspend fun getAll(): List<PatientEntity>
}

@Dao
interface AppointmentDao {
    @Upsert
    suspend fun upsert(appointment: AppointmentEntity)

    @Query("SELECT * FROM appointments ORDER BY startTimeMillis")
    fun observeAll(): Flow<List<AppointmentEntity>>

    @Query("SELECT * FROM appointments ORDER BY startTimeMillis")
    suspend fun getAll(): List<AppointmentEntity>
}

@Dao
interface ChatDao {
    @Insert(onConflict = OnConflictStrategy.IGNORE)
    suspend fun insert(message: ChatMessageEntity)

    @Query("SELECT * FROM chat_messages ORDER BY sentAt")
    fun observeAll(): Flow<List<ChatMessageEntity>>

    @Query("SELECT * FROM chat_messages ORDER BY sentAt")
    suspend fun getAll(): List<ChatMessageEntity>
}

@Dao
interface FileDao {
    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun insert(file: FileEntity)

    @Query("SELECT * FROM files WHERE id = :id")
    suspend fun getById(id: String): FileEntity?

    @Query("SELECT * FROM files ORDER BY uploadedAt DESC")
    fun observeAll(): Flow<List<FileEntity>>

    @Query("SELECT * FROM files ORDER BY uploadedAt DESC")
    suspend fun getAll(): List<FileEntity>
}
