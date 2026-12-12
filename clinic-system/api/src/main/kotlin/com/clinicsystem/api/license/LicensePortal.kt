package com.clinicsystem.api.license

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI
import java.net.URLEncoder
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put

/** The answer to an activation: a signed licence, or the portal's own (Arabic) reason for refusing. */
sealed class ActivationResult {
    data class Activated(val license: SignedLicense) : ActivationResult()
    data class Refused(val message: String) : ActivationResult()
}

/** The answer to a check-in. Only an explicit refusal counts as [STOPPED]; anything else changes nothing. */
enum class CheckResult { ACTIVE, STOPPED, UNREACHABLE }

/** The licensing portal on the hosting (AWS), the same one that licenses the clinic system's other editions. */
interface LicensePortal {
    /** Throws [IOException] when the portal cannot be reached. */
    fun activate(code: String, machineId: String, machineName: String): ActivationResult

    fun check(code: String, machineId: String): CheckResult
}

class HttpLicensePortal(private val baseUrl: String) : LicensePortal {
    private val json = Json { ignoreUnknownKeys = true }

    override fun activate(code: String, machineId: String, machineName: String): ActivationResult {
        val body = buildJsonObject {
            put("code", code)
            put("machine_id", machineId)
            put("machine_name", machineName.take(100))
            put("product", LicenseManager.PRODUCT)
        }.toString()
        val (status, text) = request("POST", "$baseUrl/api/v1/offline/activate", body)
        val obj = runCatching { json.parseToJsonElement(text).jsonObject }.getOrNull()
        if (status == 200) {
            val license = obj?.get("license")?.jsonObject ?: throw IOException("Unexpected answer from the licensing portal")
            fun field(name: String) = license[name]?.jsonPrimitive?.contentOrNull ?: throw IOException("Licence without $name")
            return ActivationResult.Activated(SignedLicense(field("payload"), field("signature"), field("public_key")))
        }
        if (status in 400..499) {
            val message = obj?.message() ?: "رمز التفعيل غير مقبول."
            return ActivationResult.Refused(message)
        }
        throw IOException("Licensing portal answered $status")
    }

    override fun check(code: String, machineId: String): CheckResult = runCatching {
        val url = "$baseUrl/api/v1/offline/latest?code=${enc(code)}&machine=${enc(machineId)}"
        when (request("GET", url, null).first) {
            200 -> CheckResult.ACTIVE
            403 -> CheckResult.STOPPED
            else -> CheckResult.UNREACHABLE
        }
    }.getOrElse { CheckResult.UNREACHABLE }

    private fun JsonObject.message(): String? = this["message"]?.let { runCatching { it.jsonPrimitive.contentOrNull }.getOrNull() }

    private fun enc(value: String) = URLEncoder.encode(value, "UTF-8")

    private fun request(method: String, url: String, body: String?): Pair<Int, String> {
        val connection = URI(url).toURL().openConnection() as HttpURLConnection
        try {
            connection.requestMethod = method
            connection.connectTimeout = 15_000
            connection.readTimeout = 20_000
            connection.setRequestProperty("Accept", "application/json")
            if (body != null) {
                connection.doOutput = true
                connection.setRequestProperty("Content-Type", "application/json; charset=utf-8")
                connection.outputStream.use { it.write(body.toByteArray()) }
            }
            val status = connection.responseCode
            val stream = if (status >= 400) connection.errorStream else connection.inputStream
            val text = stream?.bufferedReader()?.use { it.readText() }.orEmpty()
            return status to text
        } finally {
            connection.disconnect()
        }
    }
}
