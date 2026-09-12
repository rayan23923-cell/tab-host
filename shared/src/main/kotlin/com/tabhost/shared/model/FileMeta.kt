package com.tabhost.shared.model

import kotlinx.serialization.Serializable

@Serializable
data class FileMeta(
    val id: String,
    val fileName: String,
    val sizeBytes: Long,
    val mimeType: String,
    val uploadedByDeviceId: String,
    val uploadedAt: Long = System.currentTimeMillis(),
)
