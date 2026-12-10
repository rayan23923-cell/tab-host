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
    val urls = buildList {
        ready?.let { add(it.url) }
        ready?.addressUrl?.let { add(it) }
    }
    val links = urls.mapIndexed { i, url ->
        val label = if (i == 0) "بالاسم" else "بالرقم"
        """<a class="link" href="${escape(url)}"><span class="tag">$label</span><span class="url" dir="ltr">${escape(url)}</span><span class="go">فتح ←</span></a>"""
    }.joinToString("\n")
    val probe = escape(urls.lastOrNull() ?: "")
    val fingerprint = certificateFingerprint(caPem)
    return """<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>شهادة الاتصال الآمن · Azo</title>
<style>
  :root { color-scheme: light dark; --fg:#152033; --muted:#5e6879; --bg:#eef2f8; --card:#fff; --accent:#0b6bcb; --accent2:#0a8f7a; --soft:#e7f0fb; --line:#dde3ee; --ok:#11845b; --okbg:#e3f6ee; --warn:#a35b00; --warnbg:#fff3df; }
  @media (prefers-color-scheme: dark) { :root { --fg:#e9edf5; --muted:#a2abbb; --bg:#0f131a; --card:#181d27; --accent:#5aa9ff; --accent2:#3fd0b4; --soft:#1d2a3c; --line:#2a3141; --ok:#4fd39a; --okbg:#143327; --warn:#ffb65c; --warnbg:#3a2a12; } }
  * { box-sizing: border-box; }
  body { margin:0; font-family: system-ui, "Segoe UI", Tahoma, sans-serif; background:var(--bg); color:var(--fg); line-height:1.7; }
  .hero { background: linear-gradient(135deg, #0b5fb8, #0a8a75); color:#fff; padding: 32px 16px 72px; text-align:center; }
  .hero svg { width:56px; height:56px; background:rgba(255,255,255,.18); border-radius:18px; padding:12px; }
  .hero h1 { font-size:1.6rem; margin:12px 0 4px; }
  .hero p { margin:0 auto; max-width:520px; opacity:.92; }
  main { max-width: 760px; margin: -48px auto 0; padding: 0 16px 48px; }
  .card { background:var(--card); border:1px solid var(--line); border-radius:18px; padding:20px; margin:0 0 16px; box-shadow: 0 6px 24px rgba(16,32,64,.06); }
  .step { display:flex; gap:14px; align-items:flex-start; }
  .num { flex:none; width:34px; height:34px; border-radius:50%; background:var(--soft); color:var(--accent); font-weight:700; display:grid; place-items:center; }
  .step > div { flex:1; min-width:0; }
  h2 { font-size:1.15rem; margin:2px 0 8px; }
  .button { display:inline-flex; align-items:center; gap:8px; background:var(--accent); color:#fff; text-decoration:none; padding:14px 22px; border-radius:12px; font-weight:700; font-size:1.05rem; border:0; cursor:pointer; font-family:inherit; }
  .button.ghost { background:var(--soft); color:var(--accent); font-size:.9rem; padding:8px 14px; }
  .muted { color:var(--muted); font-size:.9rem; }
  details { margin-top:12px; }
  summary { cursor:pointer; color:var(--muted); font-size:.9rem; }
  code { display:block; direction:ltr; text-align:left; word-break:break-all; font-size:.78rem; background:var(--bg); border-radius:8px; padding:8px 10px; margin:8px 0; }
  .tabs { display:flex; flex-wrap:wrap; gap:8px; margin:4px 0 14px; }
  .tabs button { font-family:inherit; font-size:.95rem; border:1px solid var(--line); background:transparent; color:var(--fg); border-radius:999px; padding:7px 16px; cursor:pointer; }
  .tabs button[aria-selected="true"] { background:var(--accent); border-color:var(--accent); color:#fff; font-weight:700; }
  .panel[hidden] { display:none; }
  .panel ol { padding-inline-start: 22px; margin:0; }
  .panel li { margin-bottom:8px; }
  .hint { font-size:.85rem; color:var(--muted); background:var(--bg); border-radius:10px; padding:8px 12px; margin-top:10px; }
  .link { display:flex; align-items:center; gap:10px; text-decoration:none; color:var(--fg); border:1px solid var(--line); border-radius:12px; padding:12px 14px; margin:8px 0; }
  .link:hover { border-color:var(--accent); }
  .tag { flex:none; font-size:.75rem; background:var(--soft); color:var(--accent); border-radius:999px; padding:2px 10px; }
  .url { flex:1; min-width:0; word-break:break-all; text-align:left; font-weight:600; font-size:.95rem; }
  .go { flex:none; color:var(--accent); font-weight:700; }
  .status { display:none; border-radius:12px; padding:12px 14px; margin-top:12px; font-weight:600; }
  .status.ok { display:block; background:var(--okbg); color:var(--ok); }
  .status.bad { display:block; background:var(--warnbg); color:var(--warn); }
  .status.wait { display:block; background:var(--soft); color:var(--accent); }
  .row { display:flex; flex-wrap:wrap; gap:8px; align-items:center; }
  footer { text-align:center; }
  footer a { color:var(--accent); }
</style>
</head>
<body>
<header class="hero">
  <svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/><path d="M12 15v2"/></svg>
  <h1>تفعيل الاتصال الآمن</h1>
  <p>ثبّت شهادة العيادة <strong>مرة واحدة</strong> على هذا الجهاز ليفتح النظام بالقفل الآمن ودون تحذيرات. لا يحتاج إنترنت.</p>
</header>
<main>
  <div class="card" id="already" hidden>
    <div class="status ok" style="margin:0">✓ هذا الجهاز يثق بشهادة العيادة، والاتصال الحالي آمن. لا حاجة لأي خطوة.</div>
  </div>

  <section class="card step">
    <span class="num">١</span>
    <div>
      <h2>حمّل شهادة العيادة</h2>
      <a class="button" href="/ca.crt" download="azo-clinic-ca.crt">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 3v12"/><path d="m7 10 5 5 5-5"/><path d="M5 21h14"/></svg>
        تحميل الشهادة
      </a>
      <p class="muted" style="margin:10px 0 0">الملف: <span dir="ltr">azo-clinic-ca.crt</span> · الاسم داخل الجهاز: <span dir="ltr">Azo Clinic local CA</span></p>
      <details>
        <summary>البصمة للتحقق (اختياري)</summary>
        <code id="fp">$fingerprint</code>
        <button class="button ghost" type="button" id="copy">نسخ البصمة</button>
      </details>
    </div>
  </section>

  <section class="card step">
    <span class="num">٢</span>
    <div>
      <h2>ثبّتها على جهازك</h2>
      <div class="tabs" role="tablist">
        <button type="button" role="tab" data-os="android">أندرويد</button>
        <button type="button" role="tab" data-os="ios">آيفون وآيباد</button>
        <button type="button" role="tab" data-os="windows">ويندوز</button>
        <button type="button" role="tab" data-os="mac">ماك</button>
      </div>
      <div class="panel" data-os="android">
        <ol>
          <li>حمّل الشهادة من الزر أعلاه.</li>
          <li>افتح <strong>الإعدادات</strong> وابحث عن «<strong>شهادة CA</strong>» (أو: الأمان ← التشفير وبيانات الاعتماد ← تثبيت شهادة ← شهادة CA).</li>
          <li>اضغط «التثبيت على أي حال»، ثم اختر ملف <span dir="ltr">azo-clinic-ca.crt</span> من التنزيلات.</li>
        </ol>
        <div class="hint">تختلف أسماء القوائم قليلاً حسب الشركة؛ البحث في الإعدادات عن «CA» هو الأسرع.</div>
      </div>
      <div class="panel" data-os="ios">
        <ol>
          <li>افتح هذه الصفحة في <strong>Safari</strong>، اضغط زر التحميل ثم «سماح».</li>
          <li>الإعدادات ← عام ← <strong>الشبكة الافتراضية وإدارة الجهاز</strong> ← Azo Clinic local CA ← تثبيت.</li>
          <li>الإعدادات ← عام ← حول ← <strong>إعدادات الثقة بالشهادات</strong> ← فعّل Azo Clinic local CA.</li>
        </ol>
        <div class="hint">الخطوة الثالثة ضرورية، وبدونها يبقى التحذير ظاهراً.</div>
      </div>
      <div class="panel" data-os="windows">
        <ol>
          <li>افتح الملف المحمّل ← <strong>تثبيت الشهادة</strong> (Install Certificate) ← المستخدم الحالي.</li>
          <li>اختر «وضع كافة الشهادات في المخزن التالي» ← استعراض ← <strong dir="ltr">Trusted Root Certification Authorities</strong> ← موافق ← إنهاء.</li>
          <li>أغلق المتصفح بالكامل وافتحه من جديد.</li>
        </ol>
      </div>
      <div class="panel" data-os="mac">
        <ol>
          <li>افتح الملف المحمّل فيُضاف إلى <strong dir="ltr">Keychain Access</strong>.</li>
          <li>انقر عليه مرتين ← <span dir="ltr">Trust</span> ← <span dir="ltr">When using this certificate:</span> <strong dir="ltr">Always Trust</strong>.</li>
          <li>أغلق المتصفح وافتحه من جديد.</li>
        </ol>
      </div>
    </div>
  </section>

  <section class="card step">
    <span class="num">٣</span>
    <div>
      <h2>افتح النظام بالرابط الآمن</h2>
      ${if (links.isEmpty()) "<p class=\"muted\">الشهادة قيد التجهيز، أعد تحميل الصفحة بعد دقيقة.</p>" else links}
      <div class="row" style="margin-top:6px">
        ${if (probe.isEmpty()) "" else "<button class=\"button ghost\" type=\"button\" id=\"check\" data-url=\"$probe\">تحقّق من التثبيت</button>"}
      </div>
      <div class="status" id="result"></div>
      <p class="muted">إذا لم يفتح رابط «بالاسم» على جهاز ما، استخدم رابط «بالرقم». الرابط الحالي يظهر دائماً في تطبيق السيرفر.</p>
    </div>
  </section>

  <footer class="muted"><a href="/">العودة إلى النظام</a></footer>
</main>
<script>
(function () {
  var ua = navigator.userAgent || "";
  var os = /android/i.test(ua) ? "android"
    : (/iphone|ipad|ipod/i.test(ua) || (/macintosh/i.test(ua) && navigator.maxTouchPoints > 1)) ? "ios"
    : /windows/i.test(ua) ? "windows"
    : /macintosh|mac os/i.test(ua) ? "mac" : "android";
  function show(name) {
    document.querySelectorAll(".tabs button").forEach(function (b) { b.setAttribute("aria-selected", b.dataset.os === name ? "true" : "false"); });
    document.querySelectorAll(".panel").forEach(function (p) { p.hidden = p.dataset.os !== name; });
  }
  document.querySelectorAll(".tabs button").forEach(function (b) { b.addEventListener("click", function () { show(b.dataset.os); }); });
  show(os);

  if (location.protocol === "https:") document.getElementById("already").hidden = false;

  var copy = document.getElementById("copy");
  if (copy) copy.addEventListener("click", function () {
    var text = document.getElementById("fp").textContent;
    var done = function () { copy.textContent = "تم النسخ ✓"; setTimeout(function () { copy.textContent = "نسخ البصمة"; }, 2000); };
    if (navigator.clipboard && window.isSecureContext) navigator.clipboard.writeText(text).then(done, function () {});
    else { var r = document.createRange(); r.selectNodeContents(document.getElementById("fp")); var s = getSelection(); s.removeAllRanges(); s.addRange(r); try { document.execCommand("copy"); done(); } catch (e) {} }
  });

  // A request to the HTTPS address only succeeds once this browser trusts the clinic's CA.
  var check = document.getElementById("check");
  var result = document.getElementById("result");
  if (check) check.addEventListener("click", function () {
    result.className = "status wait"; result.textContent = "جارٍ التحقق…";
    var timer = setTimeout(function () { fail(); }, 6000), finished = false;
    function fail() { if (finished) return; finished = true; result.className = "status bad"; result.textContent = "لم يكتمل التثبيت بعد على هذا المتصفح. أكمل الخطوة ٢ ثم أغلق المتصفح وافتحه وأعد المحاولة."; }
    fetch(check.dataset.url + "health", { mode: "no-cors", cache: "no-store" }).then(function () {
      if (finished) return; finished = true; clearTimeout(timer);
      result.className = "status ok"; result.textContent = "✓ ممتاز! الشهادة مثبّتة. افتح النظام من أحد الروابط أعلاه.";
    }, function () { clearTimeout(timer); fail(); });
  });
})();
</script>
</body>
</html>
"""
}
