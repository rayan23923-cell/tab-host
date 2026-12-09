package com.clinicsystem.api.routes

import com.clinicsystem.api.dto.DiscoveredPrinterResponse
import com.clinicsystem.api.dto.PrinterTransportResponse
import com.clinicsystem.api.dto.ServerPrintersResponse
import com.clinicsystem.api.dto.SetDefaultPrinterRequest
import com.clinicsystem.api.plugins.authenticate
import com.clinicsystem.api.plugins.requirePermission
import com.clinicsystem.api.printing.FORMAT_ESCPOS
import com.clinicsystem.api.printing.FORMAT_PDF
import com.clinicsystem.api.printing.NoPrinterException
import com.clinicsystem.api.printing.PrintJobRecord
import com.clinicsystem.api.printing.PrintService
import com.clinicsystem.api.printing.ROLE_DOCUMENT
import com.clinicsystem.api.printing.ROLE_RECEIPT
import com.clinicsystem.api.printing.ServerPrinter
import com.clinicsystem.core.error.AppException
import com.clinicsystem.identity.auth.JwtService
import com.clinicsystem.identity.user.ClinicUser
import com.clinicsystem.identity.user.ClinicUserRepository
import io.ktor.http.content.PartData
import io.ktor.http.content.forEachPart
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.receive
import io.ktor.server.request.receiveMultipart
import io.ktor.server.response.respond
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.post
import io.ktor.server.routing.put
import io.ktor.server.routing.route
import io.ktor.utils.io.toByteArray
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/** Same permission the app uses for its own printer settings screen. */
private const val PERMISSION_PRINTERS = "printers"

/**
 * Printing on the printers attached to the server machine. Printers belong to the machine, not
 * to a clinic, so these routes are not under /clinics/{id}.
 *
 * * Any signed-in user may list printers and send jobs (they print from their own screens).
 * * Adding, removing and choosing defaults needs the `printers` permission.
 * * A job is a multipart upload: a `file` part with the bytes (ESC/POS or PDF) and the fields
 *   `role` (receipt|document), `format` (escpos|pdf), optional `printerId`, `paper`, `copies`, `title`.
 */
fun Route.printRoutes(print: PrintService, clinicUsers: ClinicUserRepository, jwtService: JwtService) {
    route("/api/v1/print") {
        get("/printers") {
            call.requireActiveUser(jwtService, clinicUsers)
            call.respond(print.response())
        }

        get("/discover") {
            call.requirePermission(jwtService, clinicUsers, PERMISSION_PRINTERS)
            val kind = call.request.queryParameters["kind"]?.takeIf { it.isNotBlank() }
            val found = withContext(Dispatchers.IO) { print.discover(kind) }
            call.respond(found.map { DiscoveredPrinterResponse(it.kind, it.address, it.name, it.detail) })
        }

        post("/printers") {
            call.requirePermission(jwtService, clinicUsers, PERMISSION_PRINTERS)
            val printer = call.receive<ServerPrinter>()
            validating { print.savePrinter(printer) }
            call.respond(print.response())
        }

        delete("/printers/{id}") {
            call.requirePermission(jwtService, clinicUsers, PERMISSION_PRINTERS)
            print.deletePrinter(call.parameters["id"].orEmpty())
            call.respond(print.response())
        }

        put("/defaults") {
            call.requirePermission(jwtService, clinicUsers, PERMISSION_PRINTERS)
            val req = call.receive<SetDefaultPrinterRequest>()
            validating { print.setDefault(if (req.role == ROLE_DOCUMENT) ROLE_DOCUMENT else ROLE_RECEIPT, req.printerId) }
            call.respond(print.response())
        }

        post("/printers/{id}/test") {
            val user = call.requireActiveUser(jwtService, clinicUsers)
            val id = call.parameters["id"].orEmpty()
            call.respond(runJob { print.testPrint(id, user.username) })
        }

        post("/jobs") {
            val user = call.requireActiveUser(jwtService, clinicUsers)
            val fields = mutableMapOf<String, String>()
            var bytes: ByteArray? = null
            call.receiveMultipart().forEachPart { part ->
                when (part) {
                    is PartData.FileItem -> if (bytes == null) bytes = part.provider().toByteArray()
                    is PartData.FormItem -> fields[part.name.orEmpty()] = part.value
                    else -> Unit
                }
                part.dispose()
            }
            val data = bytes ?: throw AppException.Validation("MISSING_FILE", "No print data was sent")
            val format = if (fields["format"] == FORMAT_PDF) FORMAT_PDF else FORMAT_ESCPOS
            val role = fields["role"] ?: if (format == FORMAT_PDF) ROLE_DOCUMENT else ROLE_RECEIPT
            call.respond(
                runJob {
                    print.print(
                        role = if (role == ROLE_DOCUMENT) ROLE_DOCUMENT else ROLE_RECEIPT,
                        printerId = fields["printerId"]?.takeIf { it.isNotBlank() },
                        format = format,
                        data = data,
                        paper = fields["paper"] ?: "A4",
                        copies = fields["copies"]?.toIntOrNull() ?: 1,
                        title = fields["title"].orEmpty(),
                        by = user.username,
                    )
                },
            )
        }
    }
}

private fun PrintService.response(): ServerPrintersResponse {
    val s = settings()
    return ServerPrintersResponse(
        printers = s.printers,
        defaultReceiptId = s.defaultReceiptId,
        defaultDocumentId = s.defaultDocumentId,
        transports = transports.map { PrinterTransportResponse(it.kind, it.labelAr, it.labelEn, it.supportsPdf) },
        recentJobs = recentJobs(),
    )
}

private inline fun <T> validating(block: () -> T): T = try {
    block()
} catch (e: IllegalArgumentException) {
    throw AppException.Validation("INVALID_PRINTER", e.message ?: "Invalid printer")
}

/** Runs a job off the request thread and turns its failure into an answer the app can show. */
private suspend fun runJob(block: () -> PrintJobRecord): PrintJobRecord = withContext(Dispatchers.IO) {
    try {
        block()
    } catch (e: NoPrinterException) {
        throw AppException.NotFound("NO_PRINTER", e.message ?: "No printer")
    } catch (e: IllegalArgumentException) {
        throw AppException.Validation("INVALID_PRINT_JOB", e.message ?: "Invalid print job")
    } catch (e: AppException) {
        throw e
    } catch (e: Exception) {
        throw AppException.Unavailable("PRINT_FAILED", e.message ?: "Printing failed")
    }
}

private suspend fun ApplicationCall.requireActiveUser(jwtService: JwtService, clinicUsers: ClinicUserRepository): ClinicUser {
    val principal = authenticate(jwtService)
    val user = clinicUsers.findById(principal.userId)
        ?: throw AppException.Unauthorized(message = "Account no longer exists")
    if (!user.isActive) throw AppException.Unauthorized(code = "ACCOUNT_DISABLED", message = "This account has been disabled")
    return user
}
