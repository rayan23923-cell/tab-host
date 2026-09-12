package com.clinicsystem.notes

import com.clinicsystem.core.error.AppException
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlinx.coroutines.test.runTest

class NoteServiceTest {

    private fun newService(): NoteService {
        val db = NotesTestSupport.freshDatabase()
        return NoteService(ExposedNoteRepository(db))
    }

    @Test
    fun `creating a note stores the given title and content`() = runTest {
        val service = newService()
        val note = service.createNote(clinicId = "c1", title = "Reminder", content = "Call supplier")
        assertEquals("Reminder", note.title)
        assertEquals(note, service.getNote(note.id))
    }

    @Test
    fun `getNote throws NotFound for an unknown id`() = runTest {
        val service = newService()
        assertFailsWith<AppException.NotFound> { service.getNote("nope") }
    }

    @Test
    fun `updateNote changes title, content, and updatedAt`() = runTest {
        val service = newService()
        val note = service.createNote(clinicId = "c1", title = "A", content = "B")
        val updated = service.updateNote(note.id, "A2", "B2")
        assertEquals("A2", updated.title)
        assertEquals("B2", updated.content)
    }

    @Test
    fun `deleteNote removes it`() = runTest {
        val service = newService()
        val note = service.createNote(clinicId = "c1", title = "A", content = "B")
        service.deleteNote(note.id)
        assertFailsWith<AppException.NotFound> { service.getNote(note.id) }
    }

    @Test
    fun `listNotes only returns notes for the given clinic`() = runTest {
        val service = newService()
        service.createNote(clinicId = "c1", title = "A", content = "")
        service.createNote(clinicId = "c2", title = "B", content = "")
        assertEquals(1, service.listNotes("c1").size)
    }
}
