package com.clinicsystem.api.dto

import kotlinx.serialization.Serializable

@Serializable
data class SmsStatusResponse(val available: Boolean)

@Serializable
data class SendSmsRequest(val phoneNumber: String, val message: String)

@Serializable
data class SendSmsResponse(val status: String, val reason: String? = null)
