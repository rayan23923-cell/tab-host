package com.clinicsystem.notes

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue
import kotlinx.coroutines.test.runTest

class TodoItemServiceTest {

    private fun newService(): TodoItemService {
        val db = NotesTestSupport.freshDatabase()
        return TodoItemService(ExposedTodoItemRepository(db))
    }

    @Test
    fun `creating an item defaults isCompleted to false`() = runTest {
        val service = newService()
        val item = service.createItem(clinicId = "c1", title = "Restock gloves")
        assertFalse(item.isCompleted)
        assertEquals(item, service.getItem(item.id))
    }

    @Test
    fun `getItem throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getItem("nope") }
    }

    @Test
    fun `setCompleted toggles the flag`() = runTest {
        val service = newService()
        val item = service.createItem(clinicId = "c1", title = "A")
        val updated = service.setCompleted(item.id, true)
        assertTrue(updated.isCompleted)
    }

    @Test
    fun `deleteItem removes it`() = runTest {
        val service = newService()
        val item = service.createItem(clinicId = "c1", title = "A")
        service.deleteItem(item.id)
        assertFailsWith<AppException.NotFound> { service.getItem(item.id) }
    }

    @Test
    fun `listItems only returns items for the given clinic`() = runTest {
        val service = newService()
        service.createItem(clinicId = "c1", title = "A")
        service.createItem(clinicId = "c2", title = "B")
        assertEquals(1, service.listItems("c1").size)
    }
}
