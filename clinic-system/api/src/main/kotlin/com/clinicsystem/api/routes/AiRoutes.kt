package com.clinicsystem.api.routes

import com.clinicsystem.ai.AiService
import com.clinicsystem.ai.DentalChartSuggestions
import com.clinicsystem.api.dto.AiStatusResponse
import com.clinicsystem.api.dto.DentalChartExtractionRequest
import com.clinicsystem.api.plugins.requireClinicAccess
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUserRepository
import io.ktor.server.request.receive
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.route

/** Matches the Flutter client's own `ai_assistant` permission group — an admin decides which
 * roles may use the AI features from the same Role Templates screen as every other feature,
 * independently of whether the server has AI turned on at all (see [AiService]). */
private const val PERMISSION_AI = "ai_assistant"

/**
 * Lets the client ask, up front, whether it's worth showing any AI-assisted UI at all — the
 * server may have AI turned off entirely ([AiService.isAvailable]), or this caller's role may not
 * be granted [PERMISSION_AI]. Every AI feature is additive on top of the app's existing
 * (already-offline-capable) flows, so a "false" response here — or this call simply failing
 * because there's no network — just means the AI entry points stay hidden; nothing else in the
 * app depends on it.
 */
fun Route.aiRoutes(ai: AiService, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/clinics/{clinicId}/ai") {
        get("/status") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_AI)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            call.respond(AiStatusResponse(enabled = ai.isAvailable()))
        }

        post("/dental-chart/extract") {
            val caller = call.requirePermission(jwtService, clinicUsers, PERMISSION_AI)
            val clinicId = call.clinicId()
            call.requireClinicAccess(caller, clinicId)
            val request = call.receive<DentalChartExtractionRequest>()
            val suggestions = ai.extractDentalChartSuggestions(request.text)
            call.respond(DentalChartSuggestions(suggestions))
        }
    }
}

private fun io.ktor.server.application.ApplicationCall.clinicId(): String =
    parameters["clinicId"] ?: throw AppException.Validation(code = "MISSING_ID", message = "Missing clinic id")
