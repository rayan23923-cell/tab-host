package com.clinicsystem.api.https

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.security.KeyPair
import java.security.interfaces.ECPublicKey
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.slf4j.LoggerFactory

private val logger = LoggerFactory.getLogger("Acme")

class AcmeException(message: String) : IOException(message)

/**
 * Just enough of RFC 8555 to get one certificate for one name through a DNS-01 challenge. Uses
 * HttpURLConnection (not java.net.http) so it also runs inside the Android server app.
 *
 * [setTxt] publishes the challenge's TXT value for `_acme-challenge.<domain>` (DuckDNS: on the domain itself)
 * and [clearTxt] removes it; [propagationDelayMs] is how long to wait for the record before asking the CA to
 * check it.
 */
class AcmeClient(
    private val directoryUrl: String,
    private val accountKey: KeyPair,
    private val setTxt: (String) -> Unit,
    private val clearTxt: () -> Unit,
    private val propagationDelayMs: Long = 60_000,
    private val pollIntervalMs: Long = 3_000,
    private val sleep: (Long) -> Unit = { Thread.sleep(it) },
) {
    private val json = Json { ignoreUnknownKeys = true }
    private lateinit var directory: JsonObject
    private var nonce: String? = null
    private var accountUrl: String? = null

    private class Response(val status: Int, val headers: Map<String, List<String>>, val body: String) {
        fun header(name: String): String? = headers.entries.firstOrNull { it.key.equals(name, ignoreCase = true) }?.value?.firstOrNull()
    }

    /** Returns (PEM certificate chain, the certificate's own key pair). */
    fun obtainCertificate(domain: String): Pair<String, KeyPair> {
        directory = json.parseToJsonElement(request("GET", directoryUrl).body).jsonObject
        ensureAccount()

        val orderResponse = signedPost(
            url("newOrder"),
            """{"identifiers":[{"type":"dns","value":"$domain"}]}""",
        )
        val orderUrl = orderResponse.header("Location") ?: throw AcmeException("newOrder returned no Location")
        var order = json.parseToJsonElement(orderResponse.body).jsonObject

        for (authzUrl in order["authorizations"]!!.jsonArray.map { it.jsonPrimitive.content }) {
            val authz = json.parseToJsonElement(postAsGet(authzUrl).body).jsonObject
            if (authz.string("status") == "valid") continue
            val challenge = (authz["challenges"] as JsonArray).map { it.jsonObject }
                .firstOrNull { it.string("type") == "dns-01" } ?: throw AcmeException("No dns-01 challenge offered")
            val keyAuthorization = challenge.string("token") + "." + jwkThumbprint(accountKey.public as ECPublicKey)
            val txt = b64url(java.security.MessageDigest.getInstance("SHA-256").digest(keyAuthorization.toByteArray()))
            setTxt(txt)
            try {
                logger.info("ACME DNS-01 record published for {}, waiting {} s before validation", domain, propagationDelayMs / 1000)
                sleep(propagationDelayMs)
                signedPost(challenge.string("url"), "{}")
                val final = poll(authzUrl) { it.string("status") != "pending" }
                if (final.string("status") != "valid") {
                    throw AcmeException("Domain validation failed: ${final["challenges"]}")
                }
            } finally {
                runCatching { clearTxt() }
            }
        }

        val certKey = newEcKeyPair()
        signedPost(order.string("finalize"), """{"csr":"${b64url(buildCsr(domain, certKey))}"}""")
        order = poll(orderUrl) { it.string("status") != "processing" && it.string("status") != "pending" && it.string("status") != "ready" }
        if (order.string("status") != "valid") throw AcmeException("Order ended as ${order.string("status")}: ${order["error"]}")
        val chain = postAsGet(order.string("certificate")).body
        if (readCertificateChain(chain).isEmpty()) throw AcmeException("CA returned no certificate")
        return chain to certKey
    }

    private fun ensureAccount() {
        if (accountUrl != null) return
        val response = signedPost(url("newAccount"), """{"termsOfServiceAgreed":true}""", useJwk = true)
        accountUrl = response.header("Location") ?: throw AcmeException("newAccount returned no Location")
    }

    private fun poll(url: String, done: (JsonObject) -> Boolean): JsonObject {
        repeat(60) {
            val body = json.parseToJsonElement(postAsGet(url).body).jsonObject
            if (done(body)) return body
            sleep(pollIntervalMs)
        }
        throw AcmeException("Timed out waiting on $url")
    }

    private fun url(name: String) = directory.string(name)

    private fun postAsGet(url: String) = signedPost(url, null)

    private fun signedPost(url: String, payload: String?, useJwk: Boolean = false): Response {
        var lastBadNonce: Response? = null
        repeat(3) {
            val protected = buildString {
                append("""{"alg":"ES256","nonce":"${freshNonce()}","url":"$url",""")
                if (useJwk) append(""""jwk":${ecJwkJson(accountKey.public as ECPublicKey)}}""")
                else append(""""kid":"${accountUrl ?: throw AcmeException("No account yet")}"}""")
            }
            val protected64 = b64url(protected.toByteArray())
            val payload64 = payload?.let { b64url(it.toByteArray()) } ?: ""
            val signature = b64url(es256(accountKey.private, "$protected64.$payload64".toByteArray()))
            val body = """{"protected":"$protected64","payload":"$payload64","signature":"$signature"}"""
            val response = request("POST", url, body)
            nonce = response.header("Replay-Nonce")
            if (response.status in 200..299) return response
            if (response.status == 400 && response.body.contains("badNonce")) {
                lastBadNonce = response
                return@repeat
            }
            throw AcmeException("ACME ${response.status} from $url: ${response.body.take(500)}")
        }
        throw AcmeException("ACME kept rejecting the nonce: ${lastBadNonce?.body?.take(300)}")
    }

    private fun freshNonce(): String {
        nonce?.let { nonce = null; return it }
        return request("HEAD", url("newNonce")).header("Replay-Nonce") ?: throw AcmeException("No Replay-Nonce")
    }

    private fun request(method: String, url: String, body: String? = null): Response {
        val connection = URL(url).openConnection() as HttpURLConnection
        connection.requestMethod = method
        connection.connectTimeout = 15_000
        connection.readTimeout = 30_000
        connection.setRequestProperty("User-Agent", "clinic-system-acme/1.0")
        if (body != null) {
            connection.doOutput = true
            connection.setRequestProperty("Content-Type", "application/jose+json")
            connection.outputStream.use { it.write(body.toByteArray()) }
        }
        val status = connection.responseCode
        val text = (if (status >= 400) connection.errorStream else connection.inputStream)
            ?.use { it.readBytes().decodeToString() }.orEmpty()
        val headers = connection.headerFields.filterKeys { it != null }
        connection.disconnect()
        return Response(status, headers, text)
    }

    private fun JsonObject.string(key: String): String =
        this[key]?.jsonPrimitive?.content ?: throw AcmeException("ACME response has no '$key'")
}
