package com.clinicsystem.api.plugins

import com.clinicsystem.core.error.AppException
import io.ktor.http.ContentType
import io.ktor.http.HttpMethod
import io.ktor.server.application.Application
import io.ktor.server.application.ApplicationCallPipeline
import io.ktor.server.application.call
import io.ktor.server.request.contentLength
import io.ktor.server.request.contentType
import io.ktor.server.request.httpMethod

/**
 * Rejects a request whose declared `Content-Length` exceeds the applicable limit before its
 * body is ever read, so an oversized upload can't consume memory just to be rejected later.
 * A multipart body (file uploads) gets the separate, larger [maxUploadBytes] limit — every
 * other request (JSON bodies) is capped at the much smaller [maxBytes].
 */
fun Application.configureRequestLimits(maxBytes: Long, maxUploadBytes: Long) {
    intercept(ApplicationCallPipeline.Plugins) {
        if (call.request.httpMethod == HttpMethod.Get || call.request.httpMethod == HttpMethod.Head) {
            return@intercept
        }
        val isMultipart = call.request.contentType().match(ContentType.MultiPart.Any)
        val limit = if (isMultipart) maxUploadBytes else maxBytes
        val declaredLength = call.request.contentLength()
        if (declaredLength != null && declaredLength > limit) {
            throw AppException.PayloadTooLarge(
                message = "Request body of $declaredLength bytes exceeds the $limit byte limit",
            )
        }
    }
}
