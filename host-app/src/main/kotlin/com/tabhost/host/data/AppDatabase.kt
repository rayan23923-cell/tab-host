package com.tabhost.host.data

import android.content.Context
import androidx.room.Database
import androidx.room.Room
import androidx.room.RoomDatabase
import com.tabhost.host.data.dao.AppointmentDao
import com.tabhost.host.data.dao.ChatDao
import com.tabhost.host.data.dao.FileDao
import com.tabhost.host.data.dao.PatientDao
import com.tabhost.host.data.entity.AppointmentEntity
import com.tabhost.host.data.entity.ChatMessageEntity
import com.tabhost.host.data.entity.FileEntity
import com.tabhost.host.data.entity.PatientEntity

@Database(
    entities = [PatientEntity::class, AppointmentEntity::class, ChatMessageEntity::class, FileEntity::class],
    version = 1,
    exportSchema = false,
)
abstract class AppDatabase : RoomDatabase() {
    abstract fun patientDao(): PatientDao
    abstract fun appointmentDao(): AppointmentDao
    abstract fun chatDao(): ChatDao
    abstract fun fileDao(): FileDao

    companion object {
        @Volatile private var instance: AppDatabase? = null

        fun get(context: Context): AppDatabase = instance ?: synchronized(this) {
            instance ?: Room.databaseBuilder(
                context.applicationContext,
                AppDatabase::class.java,
                "tabhost.db",
            ).build().also { instance = it }
        }
    }
}
