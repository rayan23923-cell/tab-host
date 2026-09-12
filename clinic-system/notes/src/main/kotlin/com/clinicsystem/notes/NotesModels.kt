package com.clinicsystem.notes

/** Matches the Flutter client's `Note` model — a free-text clinic note. */
data class Note(
    val id: String,
    val clinicId: String,
    val title: String,
    val content: String,
    val updatedAt: String,
)

/** Matches the Flutter client's `ToDoItem` model — one checklist entry on the clinic's
 * dashboard to-do list (the client's "Dashboard To-Do List" permission group). */
data class TodoItem(
    val id: String,
    val clinicId: String,
    val title: String,
    val isCompleted: Boolean,
    val createdAt: String,
)
