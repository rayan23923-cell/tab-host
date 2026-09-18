package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.SendSmsRequest
import com.clinicsystem.api.dto.SendSmsResponse
import com.clinicsystem.api.dto.SmsStatusResponse
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.core.sms.SmsSendResult
import com.clinicsystem.core.sms.SmsSender
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.route

/** Matches the Flutter client's own `patients` permission group — sending an SMS is always
 * triggered from a patient or appointment context, so it's gated the same way as reading/editing
 * that patient. */
private const val PERMISSION_PATIENTS = "patients"

/**
 * Lets the client ask, up front, whether this clinic-host install can send SMS at all — only a
 * device with a SIM and telephony hardware can (see [SmsSender]'s doc comment); most Wi-Fi-only
 * tablets can't, and the plain-JVM/docker deployment never can. A "false" response — or this call
 * simply failing offline — just means the client falls back to its own device-local SMS/WhatsApp
 * compose flow (see `MessagingService`/`showMessageComposeDialog` on the Flutter side); nothing
 * else depends on this being available.
 */
fun Route.smsRoutes(smsSender: SmsSender, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics/{clinicId}/sms") {
        get("/status") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PATIENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(SmsStatusResponse(available = smsSender.isAvailable()))
        }

        post("/send") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_PATIENTS)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<SendSmsRequest>()

            if (request.phoneNumber.isBlank()) {
                throw AppException.Validation(code = "INVALID_PHONE_NUMBER", message = "Phone number must not be blank")
            }
            if (request.message.isBlank()) {
                throw AppException.Validation(code = "INVALID_MESSAGE", message = "Message must not be blank")
            }

            val response = when (val result = smsSender.send(request.phoneNumber, request.message)) {
                is SmsSendResult.Sent -> SendSmsResponse(status = "sent")
                is SmsSendResult.Failed -> SendSmsResponse(status = "failed", reason = result.reason)
                is SmsSendResult.Unavailable -> SendSmsResponse(status = "unavailable", reason = "This server has no SMS-capable hardware/SIM")
            }
            call.respond(response)
        }
    }
}

private fun io.ktor.server.application.ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")
