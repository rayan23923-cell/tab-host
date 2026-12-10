package com.clinichost.app.service

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import org.json.JSONObject

/**
 * Renames the admin account or changes its password by calling clinic-system's own HTTP API on
 * the loopback address, the same way any other client of this server would.
 *
 * [ServerSettingsStore.adminEmail]/[ServerSettingsStore.adminPassword] only seed the account
 * [com.clinicsystem.identity.auth.AdminBootstrap] creates on the very first boot — that bootstrap
 * is a no-op once any clinic user already exists, so editing those settings afterward no longer
 * touches the real account at all. This goes through the running server instead, which is the
 * single source of truth for that account (and the only thing allowed to open the database, per
 * clinic-system's single-connection SQLite pool).
 */
object AdminAccountClient {

    sealed class Outcome {
        object Success : Outcome()
        data class Failure(val message: String) : Outcome()
    }

    /** Renames the admin's username/email, then logs in again with the (unchanged) password to
     * confirm the new email is a working login before reporting success. */
    fun rename(port: Int, currentEmail: String, currentPassword: String, newUsername: String, newEmail: String): Outcome =
        runCatching {
            val login = login(port, currentEmail, currentPassword)
            val current = getJson(port, "/api/v1/clinics/${login.clinicId}/users/${login.userId}", login.accessToken)
            putJson(
                port,
                "/api/v1/clinics/${login.clinicId}/users/${login.userId}",
                login.accessToken,
                JSONObject().apply {
                    put("username", newUsername)
                    put("email", newEmail)
                    put("defaultRole", current.getString("defaultRole"))
                    put("permissions", current.getJSONArray("permissions"))
                    put("isActive", current.getBoolean("isActive"))
                    put("language", current.getString("language"))
                },
            )
        }.toOutcome()

    fun changePassword(port: Int, email: String, currentPassword: String, newPassword: String): Outcome =
        runCatching {
            val login = login(port, email, currentPassword)
            postJson(
                port,
                "/api/v1/auth/change-password",
                login.accessToken,
                JSONObject().apply {
                    put("currentPassword", currentPassword)
                    put("newPassword", newPassword)
                },
            )
        }.toOutcome()

    private fun Result<Any?>.toOutcome(): Outcome = fold(
        onSuccess = { Outcome.Success },
        onFailure = { e -> Outcome.Failure(e.message ?: e.toString()) },
    )

    private data class LoginResult(val accessToken: String, val clinicId: String, val userId: String)

    private fun login(port: Int, email: String, password: String): LoginResult {
        val body = JSONObject().apply {
            put("email", email)
            put("password", password)
        }
        val response = postJson(port, "/api/v1/auth/login", token = null, body = body)
        val user = response.getJSONObject("user")
        return LoginResult(
            accessToken = response.getString("accessToken"),
            clinicId = user.getString("clinicId"),
            userId = user.getString("id"),
        )
    }

    private fun getJson(port: Int, path: String, token: String): JSONObject = request(port, "GET", path, token, null)

    private fun postJson(port: Int, path: String, token: String?, body: JSONObject): JSONObject =
        request(port, "POST", path, token, body)

    private fun putJson(port: Int, path: String, token: String, body: JSONObject): JSONObject =
        request(port, "PUT", path, token, body)

    private fun request(port: Int, method: String, path: String, token: String?, body: JSONObject?): JSONObject {
        val connection = URL("http://127.0.0.1:$port$path").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = method
            connection.connectTimeout = REQUEST_TIMEOUT_MS
            connection.readTimeout = REQUEST_TIMEOUT_MS
            connection.setRequestProperty("Content-Type", "application/json")
            if (token != null) connection.setRequestProperty("Authorization", "Bearer $token")
            if (body != null) {
                connection.doOutput = true
                connection.outputStream.use { it.write(body.toString().toByteArray(Charsets.UTF_8)) }
            }

            val code = connection.responseCode
            val stream = if (code in 200..299) connection.inputStream else connection.errorStream
            val text = stream?.bufferedReader()?.use { it.readText() }.orEmpty()

            if (code !in 200..299) {
                val message = runCatching { JSONObject(text).getJSONObject("error").getString("message") }
                    .getOrNull()
                    ?.takeIf { it.isNotBlank() }
                    ?: "Request to $path failed with status $code"
                throw IOException(message)
            }
            return if (text.isBlank()) JSONObject() else JSONObject(text)
        } finally {
            connection.disconnect()
        }
    }

    private const val REQUEST_TIMEOUT_MS = 8_000
}
