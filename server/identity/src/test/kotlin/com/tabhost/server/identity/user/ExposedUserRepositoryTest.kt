package com.tabhost.server.identity.user

import com.tabhost.server.identity.IdentityTestSupport
import kotlinx.coroutines.test.runTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class ExposedUserRepositoryTest {

    @Test
    fun `inserts and finds a user by id and username`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val repository = ExposedUserRepository(db)

        val user = User(
            id = "u1",
            username = "dr.smith",
            passwordHash = "hashed",
            fullName = "Dr Smith",
            isActive = true,
            createdAt = "2026-01-01T00:00:00Z",
            updatedAt = "2026-01-01T00:00:00Z",
        )
        repository.insert(user)

        assertEquals(user, repository.findById("u1"))
        assertEquals(user, repository.findByUsername("dr.smith"))
        assertNull(repository.findByUsername("nobody"))
    }

    @Test
    fun `update changes mutable fields`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val repository = ExposedUserRepository(db)

        val user = User("u1", "dr.smith", "hashed", "Dr Smith", true, "t", "t")
        repository.insert(user)

        repository.update(user.copy(fullName = "Dr John Smith", isActive = false, updatedAt = "later"))

        val reloaded = repository.findById("u1")!!
        assertEquals("Dr John Smith", reloaded.fullName)
        assertTrue(!reloaded.isActive)
    }

    @Test
    fun `count reflects number of inserted users`() = runTest {
        val (db, _) = IdentityTestSupport.freshDatabase()
        val repository = ExposedUserRepository(db)

        assertEquals(0, repository.count())
        repository.insert(User("u1", "a", "h", "A", true, "t", "t"))
        repository.insert(User("u2", "b", "h", "B", true, "t", "t"))

        assertEquals(2, repository.count())
        assertEquals(2, repository.listAll().size)
    }
}
