package com.clinicsystem.api.routes

import com.clinicsystem.api.https.LocalHttps
import com.clinicsystem.api.https.LocalHttpsStatus
import io.ktor.http.ContentDisposition
import io.ktor.http.ContentType
import io.ktor.http.HttpHeaders
import io.ktor.http.HttpStatusCode
import io.ktor.server.response.header
import io.ktor.server.response.respondText
import io.ktor.server.routing.Route
import io.ktor.server.routing.get
import java.security.MessageDigest
import java.util.Base64

/**
 * One-time setup for the offline HTTPS mode: `/ca.crt` is the clinic's own certificate authority and
 * `/https-setup` explains, in Arabic, how to trust it on each kind of device. Both work over plain HTTP
 * (port 8080) on purpose: a device that does not trust the CA yet cannot open the HTTPS address.
 * Only the public CA certificate is ever served; its private key never leaves the server.
 */
fun Route.httpsSetupRoutes(caPem: () -> String? = { LocalHttps.caCertificatePem }) {
    get("/ca.crt") {
        val pem = caPem()
        if (pem == null) {
            call.respondText("Offline HTTPS is not enabled on this server", status = HttpStatusCode.NotFound)
            return@get
        }
        call.response.header(
            HttpHeaders.ContentDisposition,
            ContentDisposition.Attachment.withParameter(ContentDisposition.Parameters.FileName, "azo-clinic-ca.crt").toString(),
        )
        call.respondText(pem, ContentType("application", "x-x509-ca-cert"))
    }
    get("/https-setup") {
        val pem = caPem()
        if (pem == null) {
            call.respondText("Offline HTTPS is not enabled on this server", status = HttpStatusCode.NotFound)
            return@get
        }
        val ready = LocalHttps.status.value as? LocalHttpsStatus.Ready
        call.respondText(httpsSetupPage(pem, ready), ContentType.Text.Html.withParameter("charset", "utf-8"))
    }
}

/** SHA-256 of the certificate, grouped like the "fingerprint" line Android, iPhone and Windows show. */
internal fun certificateFingerprint(pem: String): String {
    val der = Base64.getMimeDecoder().decode(
        pem.substringAfter("-----BEGIN CERTIFICATE-----").substringBefore("-----END CERTIFICATE-----"),
    )
    return MessageDigest.getInstance("SHA-256").digest(der).joinToString(":") { "%02X".format(it) }
}

private fun escape(s: String): String =
    s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\"", "&quot;")

internal fun httpsSetupPage(caPem: String, ready: LocalHttpsStatus.Ready?): String {
    val links = buildList {
        ready?.let { add(it.url) }
        ready?.addressUrl?.let { add(it) }
    }.joinToString("") { "<li><a href=\"${escape(it)}\" dir=\"ltr\">${escape(it)}</a></li>" }
    val fingerprint = certificateFingerprint(caPem)
    return """<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>تفعيل الاتصال الآمن</title>
<style>
  :root { color-scheme: light dark; --fg:#1d2433; --muted:#5b6475; --bg:#f6f7fb; --card:#fff; --accent:#0b6bcb; --line:#dfe3ec; }
  @media (prefers-color-scheme: dark) { :root { --fg:#e8ebf2; --muted:#a3abbb; --bg:#12151c; --card:#1b1f29; --accent:#5aa9ff; --line:#2c3240; } }
  body { margin:0; font-family: system-ui, "Segoe UI", Tahoma, sans-serif; background:var(--bg); color:var(--fg); line-height:1.7; }
  main { max-width: 720px; margin: 0 auto; padding: 24px 16px 48px; }
  h1 { font-size: 1.5rem; margin: 0 0 8px; }
  h2 { font-size: 1.1rem; margin: 0 0 8px; }
  section { background:var(--card); border:1px solid var(--line); border-radius:12px; padding:16px; margin:16px 0; }
  .button { display:inline-block; background:var(--accent); color:#fff; text-decoration:none; padding:12px 20px; border-radius:10px; font-weight:600; }
  .muted { color:var(--muted); font-size:.9rem; }
  code { direction:ltr; unicode-bidi:embed; word-break:break-all; font-size:.8rem; }
  ol { padding-inline-start: 22px; margin: 0; }
</style>
</head>
<body>
<main>
  <h1>تفعيل الاتصال الآمن (HTTPS) على هذا الجهاز</h1>
  <p>هذه الخطوة تتم <strong>مرة واحدة فقط</strong> لكل جهاز، ولا تحتاج إنترنت. بعدها يفتح النظام بالقفل الآمن دون تحذير.</p>

  <section>
    <h2>١. حمّل شهادة العيادة</h2>
    <p><a class="button" href="/ca.crt">تحميل شهادة العيادة</a></p>
    <p class="muted">اسم الشهادة: Azo Clinic local CA. بصمتها للتحقق:<br><code>$fingerprint</code></p>
  </section>

  <section>
    <h2>٢. ثبّتها حسب نوع جهازك</h2>
    <h3>أندرويد</h3>
    <ol>
      <li>حمّل الشهادة من الزر أعلاه.</li>
      <li>افتح الإعدادات ← الأمان والخصوصية ← المزيد من إعدادات الأمان ← التشفير وبيانات الاعتماد ← تثبيت شهادة ← <strong>شهادة CA</strong>. (قد تختلف الأسماء قليلاً حسب الشركة، ابحث في الإعدادات عن «شهادة CA».)</li>
      <li>اختر ملف <span dir="ltr">azo-clinic-ca.crt</span> من التنزيلات ووافق على التحذير.</li>
    </ol>
    <h3>آيفون وآيباد</h3>
    <ol>
      <li>افتح هذه الصفحة في <strong>Safari</strong> واضغط زر التحميل، ثم «سماح».</li>
      <li>الإعدادات ← عام ← الشبكة الافتراضية وإدارة الجهاز ← اختر Azo Clinic local CA ← تثبيت.</li>
      <li>الإعدادات ← عام ← حول ← إعدادات الثقة بالشهادات ← فعّل Azo Clinic local CA.</li>
    </ol>
    <h3>ويندوز</h3>
    <ol>
      <li>افتح الملف المحمّل ← تثبيت الشهادة (Install Certificate) ← المستخدم الحالي.</li>
      <li>اختر «وضع كافة الشهادات في المخزن التالي» ← استعراض ← <strong>Trusted Root Certification Authorities</strong> ← موافق ← إنهاء.</li>
      <li>أغلق المتصفح بالكامل وافتحه من جديد.</li>
    </ol>
    <h3>ماك</h3>
    <ol>
      <li>افتح الملف المحمّل فيُضاف إلى Keychain Access.</li>
      <li>انقر عليه مرتين ← Trust ← When using this certificate: <strong>Always Trust</strong>.</li>
    </ol>
  </section>

  <section>
    <h2>٣. افتح النظام بالرابط الآمن</h2>
    ${if (links.isEmpty()) "<p class=\"muted\">الشهادة قيد التجهيز، أعد تحميل الصفحة بعد دقيقة.</p>" else "<ul>$links</ul>"}
    <p class="muted">إذا لم يفتح الرابط الأول (الاسم) على جهاز ما، استخدم الرابط الثاني (الرقم). يظهر الرابط الحالي دائماً في تطبيق السيرفر.</p>
  </section>
</main>
</body>
</html>
"""
}
