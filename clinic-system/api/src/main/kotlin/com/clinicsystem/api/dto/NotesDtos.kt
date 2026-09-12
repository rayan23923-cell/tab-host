package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class NoteRequest(
    val title: String,
    val content: String = "",
    val id: String? = null,
)

@Serializable
data class NoteResponse(
    val id: String,
    val clinicId: String,
    val title: String,
    val content: String,
    val updatedAt: String,
)

@Serializable
data class CreateTodoItemRequest(
    val title: String,
    val id: String? = null,
)

@Serializable
data class UpdateTodoItemRequest(
    val isCompleted: Boolean,
)

@Serializable
data class TodoItemResponse(
    val id: String,
    val clinicId: String,
    val title: String,
    val isCompleted: Boolean,
    val createdAt: String,
)
