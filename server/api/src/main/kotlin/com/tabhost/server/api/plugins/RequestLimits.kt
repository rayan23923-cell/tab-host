package com.tabhost.server.api.plugins

import com.tabhost.server.core.error.AppException
import io.ktor.server.application.Application
import io.ktor.server.application.ApplicationCallPipeline
import io.ktor.server.application.call
import io.ktor.server.request.contentLength
import io.ktor.server.request.httpMethod
import io.ktor.http.HttpMethod

/**
 * Rejects a request whose declared `Content-Length` exceeds [maxBytes] before its body is
 * ever read, so an oversized upload can't consume memory just to be rejected later. A client
 * that omits `Content-Length` (chunked transfer) is let through; every request this API
 * actually expects (small JSON bodies) always sets it.
 */
fun Application.configureRequestLimits(maxBytes: Long) {
    intercept(ApplicationCallPipeline.Plugins) {
        if (call.request.httpMethod == HttpMethod.Get || call.request.httpMethod == HttpMethod.Head) {
            return@intercept
        }
        val declaredLength = call.request.contentLength()
        if (declaredLength != null && declaredLength > maxBytes) {
            throw AppException.PayloadTooLarge(
                message = "Request body of $declaredLength bytes exceeds the $maxBytes byte limit",
            )
        }
    }
}
