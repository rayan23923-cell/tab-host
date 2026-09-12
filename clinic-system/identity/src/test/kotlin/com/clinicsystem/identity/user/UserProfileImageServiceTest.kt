package com.clinicsystem.identity.user

import com.clinicsystem.identity.IdentityTestSupport
import com.clinicsystem.identity.clinic.Clinic
import com.clinicsystem.identity.clinic.ExposedClinicRepository
import java.nio.file.Files
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlinx.coroutines.test.runTest

class UserProfileImageServiceTest {

    private suspend fun newUser(repository: ClinicUserRepository, id: String = "u1"): ClinicUser {
        val user = ClinicUser(
            id = id,
            clinicId = "c1",
            username = "dr.smith",
            email = "$id@clinic.local",
            passwordHash = "hashed",
            defaultRole = UserRole.DENTIST,
            permissions = emptyList(),
            isSuperAdmin = false,
            isActive = true,
            language = "en",
            profileImage = null,
            profileImageContentType = null,
            createdAt = "t",
            updatedAt = "t",
        )
        repository.insert(user)
        return user
    }

    private suspend fun newService(): Pair<UserProfileImageService, ClinicUserRepository> {
        val (db, _) = IdentityTestSupport.freshDatabase()
        ExposedClinicRepository(db).insert(Clinic("c1", "Test Clinic", true, "", "", "{}", "2026-01-01T00:00:00Z"))
        val repository = ExposedClinicUserRepository(db)
        val storageRoot = Files.createTempDirectory("clinicsystem-profile-images-test").toFile()
        storageRoot.deleteOnExit()
        return UserProfileImageService(repository, UserProfileImageStorage(storageRoot)) to repository
    }

    @Test
    fun `uploading an avatar writes bytes to disk and updates the user row`() = runTest {
        val (service, repository) = newService()
        val user = newUser(repository)
        val bytes = "fake-png-bytes".toByteArray()

        val updated = service.upload(user, "image/png", bytes)

        assertEquals("image/png", updated.profileImageContentType)
        assertEquals(bytes.toList(), service.readBytes(updated).readBytes().toList())
        assertEquals(updated.profileImage, repository.findById(user.id)!!.profileImage)
    }

    @Test
    fun `re-uploading overwrites the previous avatar in place`() = runTest {
        val (service, repository) = newService()
        val user = newUser(repository)

        val first = service.upload(user, "image/png", byteArrayOf(1, 2, 3))
        val second = service.upload(first, "image/jpeg", byteArrayOf(4, 5))

        assertEquals(first.profileImage, second.profileImage)
        assertEquals("image/jpeg", second.profileImageContentType)
        assertEquals(listOf<Byte>(4, 5), service.readBytes(second).readBytes().toList())
    }

    @Test
    fun `delete removes the file and clears the user's profile image fields`() = runTest {
        val (service, repository) = newService()
        val user = newUser(repository)
        val uploaded = service.upload(user, "image/png", byteArrayOf(9, 9))
        val diskFile = service.readBytes(uploaded)

        val cleared = service.delete(uploaded)

        assertNull(cleared.profileImage)
        assertNull(cleared.profileImageContentType)
        assertFalse(diskFile.exists())
        assertNull(repository.findById(user.id)!!.profileImage)
    }
}
