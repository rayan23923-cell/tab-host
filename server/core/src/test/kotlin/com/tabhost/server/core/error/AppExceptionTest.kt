package com.tabhost.server.core.error

import kotlin.test.Test
import kotlin.test.assertEquals

class AppExceptionTest {

    @Test
    fun `each variant carries its intended http status code`() {
        assertEquals(404, AppException.NotFound("PATIENT_NOT_FOUND", "no").httpStatusCode)
        assertEquals(400, AppException.Validation("BAD_INPUT", "no").httpStatusCode)
        assertEquals(409, AppException.Conflict("DUPLICATE", "no").httpStatusCode)
        assertEquals(401, AppException.Unauthorized().httpStatusCode)
        assertEquals(403, AppException.Forbidden().httpStatusCode)
        assertEquals(413, AppException.PayloadTooLarge().httpStatusCode)
        assertEquals(429, AppException.TooManyRequests().httpStatusCode)
        assertEquals(500, AppException.Internal().httpStatusCode)
    }

    @Test
    fun `code is preserved for client-side branching`() {
        val exception = AppException.NotFound("PATIENT_NOT_FOUND", "Patient not found")
        assertEquals("PATIENT_NOT_FOUND", exception.code)
        assertEquals("Patient not found", exception.message)
    }
}
