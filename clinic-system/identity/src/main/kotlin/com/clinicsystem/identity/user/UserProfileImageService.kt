package com.clinicsystem.identity.user

import com.clinicsystem.core.error.AppException
import java.io.File
import java.time.Instant

class UserProfileImageService(
    private val clinicUsers: ClinicUserRepository,
    private val storage: UserProfileImageStorage,
) {
    suspend fun upload(user: ClinicUser, contentType: String, bytes: ByteArray): ClinicUser {
        val storagePath = storage.write(user.clinicId, user.id, bytes)
        val updated = user.copy(
            profileImage = storagePath,
            profileImageContentType = contentType,
            updatedAt = Instant.now().toString(),
        )
        clinicUsers.update(updated)
        return updated
    }

    fun readBytes(user: ClinicUser): File {
        val storagePath = user.profileImage
            ?: throw AppException.NotFound(code = "PROFILE_IMAGE_NOT_FOUND", message = "This user has no profile image")
        return storage.read(storagePath)
    }

    suspend fun delete(user: ClinicUser): ClinicUser {
        user.profileImage?.let { storage.delete(it) }
        val updated = user.copy(profileImage = null, profileImageContentType = null, updatedAt = Instant.now().toString())
        clinicUsers.update(updated)
        return updated
    }
}
