package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

/** Never carries the model id, the api key, or anything else config-shaped — just whether the
 * caller may currently use AI features, so the client knows whether to show that UI at all. */
@Serializable
data class AiStatusResponse(
    val enabled: Boolean,
)

@Serializable
data class DentalChartExtractionRequest(
    val text: String,
)

@Serializable
data class AiAskRequest(
    val question: String,
)

@Serializable
data class AiAskResponse(
    val answer: String,
)
