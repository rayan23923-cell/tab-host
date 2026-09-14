package com.clinicsystem.messaging

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class MessageServiceTest {

    private fun newService(): MessageService {
        val db = MessagingTestSupport.freshDatabase()
        return MessageService(ExposedMessageRepository(db))
    }

    @Test
    fun `sending a broadcast stores a null recipient`() = runTest {
        val service = newService()
        val message = service.sendMessage(clinicId = "c1", senderId = "u1", senderName = "Reception", recipientId = null, body = "Staff meeting at 5pm")
        assertNull(message.recipientId)
        assertEquals(message, service.getMessage(message.id))
    }

    @Test
    fun `an empty message body is rejected`() = runTest {
        val service = newService()
        assertFailsWith<AppException.Validation> {
            service.sendMessage(clinicId = "c1", senderId = "u1", senderName = "Reception", recipientId = null, body = "   ")
        }
    }

    @Test
    fun `listVisibleTo includes broadcasts and this account's own direct messages only`() = runTest {
        val service = newService()
        val broadcast = service.sendMessage(clinicId = "c1", senderId = "u1", senderName = "Reception", recipientId = null, body = "Broadcast")
        val toDoctor = service.sendMessage(clinicId = "c1", senderId = "u1", senderName = "Reception", recipientId = "doctor1", body = "Patient waiting")
        val toSomeoneElse = service.sendMessage(clinicId = "c1", senderId = "u1", senderName = "Reception", recipientId = "doctor2", body = "Not for doctor1")

        val visibleToDoctor1 = service.listVisibleTo("c1", "doctor1").map { it.id }
        assertTrue(broadcast.id in visibleToDoctor1)
        assertTrue(toDoctor.id in visibleToDoctor1)
        assertTrue(toSomeoneElse.id !in visibleToDoctor1)
    }

    @Test
    fun `listVisibleTo is scoped to the given clinic`() = runTest {
        val service = newService()
        service.sendMessage(clinicId = "c1", senderId = "u1", senderName = "Reception", recipientId = null, body = "For c1")
        service.sendMessage(clinicId = "c2", senderId = "u1", senderName = "Reception", recipientId = null, body = "For c2")
        assertEquals(1, service.listVisibleTo("c1", "anyone").size)
    }

    @Test
    fun `markRead sets readAt only for the actual recipient`() = runTest {
        val service = newService()
        val message = service.sendMessage(clinicId = "c1", senderId = "u1", senderName = "Reception", recipientId = "doctor1", body = "Patient waiting")

        assertFailsWith<AppException.Forbidden> { service.markRead(message.id, "doctor2") }

        val read = service.markRead(message.id, "doctor1")
        assertNotNull(read.readAt)
    }

    @Test
    fun `markRead on a broadcast is rejected since it has no single recipient`() = runTest {
        val service = newService()
        val broadcast = service.sendMessage(clinicId = "c1", senderId = "u1", senderName = "Reception", recipientId = null, body = "Broadcast")
        assertFailsWith<AppException.Forbidden> { service.markRead(broadcast.id, "anyone") }
    }

    @Test
    fun `only the sender can edit their message`() = runTest {
        val service = newService()
        val message = service.sendMessage(clinicId = "c1", senderId = "u1", senderName = "Reception", recipientId = null, body = "Original")

        assertFailsWith<AppException.Forbidden> { service.editMessage(message.id, "u2", "Hijacked") }

        val edited = service.editMessage(message.id, "u1", "Edited")
        assertEquals("Edited", edited.body)
        assertEquals("Edited", service.getMessage(message.id).body)
    }

    @Test
    fun `editing to a blank body is rejected`() = runTest {
        val service = newService()
        val message = service.sendMessage(clinicId = "c1", senderId = "u1", senderName = "Reception", recipientId = null, body = "Original")
        assertFailsWith<AppException.Validation> { service.editMessage(message.id, "u1", "   ") }
    }

    @Test
    fun `only the sender can delete their message`() = runTest {
        val service = newService()
        val message = service.sendMessage(clinicId = "c1", senderId = "u1", senderName = "Reception", recipientId = null, body = "Original")

        assertFailsWith<AppException.Forbidden> { service.deleteMessage(message.id, "u2") }

        service.deleteMessage(message.id, "u1")
        assertFailsWith<AppException.NotFound> { service.getMessage(message.id) }
    }
}
