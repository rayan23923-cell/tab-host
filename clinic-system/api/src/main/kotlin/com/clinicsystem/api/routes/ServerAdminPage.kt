package com.clinicsystem.api.routes

/** The `/server-admin` page: plain HTML + JS (no internet in the clinic, so nothing is loaded from elsewhere). */
internal fun serverAdminPage(): String = """<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>إعدادات السيرفر · Azo</title>
<style>
  :root { color-scheme: light dark; --fg:#152033; --muted:#5e6879; --bg:#eef2f8; --card:#fff; --accent:#0b6bcb; --line:#dde3ee; --ok:#11845b; --okbg:#e3f6ee; --bad:#b42318; --badbg:#fde8e6; --soft:#e7f0fb; }
  @media (prefers-color-scheme: dark) { :root { --fg:#e9edf5; --muted:#a2abbb; --bg:#0f131a; --card:#181d27; --accent:#5aa9ff; --line:#2a3141; --ok:#4fd39a; --okbg:#143327; --bad:#ff8a80; --badbg:#3a1714; --soft:#1d2a3c; } }
  * { box-sizing:border-box; }
  body { margin:0; font-family:system-ui,"Segoe UI",Tahoma,sans-serif; background:var(--bg); color:var(--fg); line-height:1.6; }
  .hero { background:linear-gradient(135deg,#0b5fb8,#0a8a75); color:#fff; padding:28px 16px 64px; text-align:center; }
  .hero h1 { margin:8px 0 4px; font-size:24px; }
  .hero p { margin:0; opacity:.9; }
  .hero svg { width:52px; height:52px; background:rgba(255,255,255,.18); border-radius:16px; padding:11px; }
  main { max-width:760px; margin:-44px auto 40px; padding:0 14px; }
  .card { background:var(--card); border:1px solid var(--line); border-radius:18px; padding:18px 18px 14px; margin-bottom:14px; box-shadow:0 6px 20px rgba(20,40,80,.06); }
  .card h2 { margin:0 0 10px; font-size:17px; }
  .muted { color:var(--muted); font-size:14px; }
  label.f { display:block; margin:12px 0 4px; font-weight:600; font-size:15px; }
  input[type=text], input[type=password], input[type=number], select { width:100%; font:inherit; padding:11px 12px; border-radius:12px; border:1px solid var(--line); background:var(--bg); color:var(--fg); }
  input:focus, select:focus { outline:2px solid var(--accent); border-color:transparent; }
  .hint { color:var(--muted); font-size:13px; margin-top:3px; }
  .sw { display:flex; align-items:center; justify-content:space-between; gap:12px; padding:10px 0; border-bottom:1px solid var(--line); }
  .sw:last-child { border-bottom:0; }
  .sw input { width:46px; height:26px; accent-color:var(--accent); flex:none; }
  button { font:inherit; font-weight:700; border:0; border-radius:12px; padding:11px 18px; cursor:pointer; background:var(--accent); color:#fff; }
  button.sec { background:var(--soft); color:var(--accent); }
  button.danger { background:var(--badbg); color:var(--bad); }
  button:disabled { opacity:.55; cursor:default; }
  .row { display:flex; flex-wrap:wrap; gap:10px; margin-top:14px; }
  .msg { display:none; border-radius:12px; padding:10px 14px; margin:10px 0; font-weight:600; }
  .msg.ok { display:block; background:var(--okbg); color:var(--ok); }
  .msg.bad { display:block; background:var(--badbg); color:var(--bad); }
  .kv { display:grid; grid-template-columns:auto 1fr; gap:6px 14px; font-size:15px; }
  .kv b { color:var(--muted); font-weight:600; }
  .kv span { overflow-wrap:anywhere; }
  .pill { display:inline-block; padding:2px 12px; border-radius:99px; background:var(--okbg); color:var(--ok); font-weight:700; font-size:14px; }
  .top { display:flex; justify-content:space-between; align-items:center; gap:10px; }
  .hidden { display:none !important; }
  .ltr { direction:ltr; unicode-bidi:embed; }
</style>
</head>
<body>
<div class="hero">
  <svg viewBox="0 0 24 24" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="7" rx="2"/><rect x="3" y="14" width="18" height="7" rx="2"/><circle cx="7" cy="6.5" r=".6" fill="#fff"/><circle cx="7" cy="17.5" r=".6" fill="#fff"/></svg>
  <h1>إعدادات السيرفر</h1>
  <p id="sub">Azo Clinic</p>
</div>
<main>
  <div id="msg" class="msg"></div>

  <section id="unavailable" class="card hidden">
    <h2>غير متاحة هنا</h2>
    <p class="muted">هذا الخادم لا يعمل من تطبيق السيرفر (أندرويد) أو لوحة السيرفر (ويندوز)، فلا توجد إعدادات يمكن تغييرها من هذه الصفحة.</p>
  </section>

  <section id="setup" class="card hidden">
    <h2>تعيين كلمة سر السيرفر</h2>
    <p class="muted">هذه أول مرة. كلمة السر تحمي هذه الصفحة؛ ستُطلب من أي جهاز يفتحها لاحقاً.</p>
    <form id="setupForm">
      <label class="f" for="s1">كلمة السر الجديدة</label>
      <input id="s1" type="password" autocomplete="new-password" minlength="6" required>
      <label class="f" for="s2">تأكيد كلمة السر</label>
      <input id="s2" type="password" autocomplete="new-password" minlength="6" required>
      <div class="row"><button type="submit">حفظ والدخول</button></div>
    </form>
  </section>

  <section id="setupRemote" class="card hidden">
    <h2>لم تُعيَّن كلمة سر بعد</h2>
    <p class="muted">لحماية السيرفر، تُعيَّن كلمة السر أول مرة من جهاز السيرفر نفسه فقط:</p>
    <ul class="muted">
      <li>من تطبيق السيرفر: «التحكم عن بُعد» ← كلمة سر السيرفر، أو</li>
      <li>من متصفح جهاز السيرفر على العنوان <span class="ltr" id="localUrl">http://127.0.0.1:8080/server-admin</span></li>
    </ul>
  </section>

  <section id="login" class="card hidden">
    <h2>الدخول</h2>
    <form id="loginForm">
      <label class="f" for="lp">كلمة سر السيرفر</label>
      <input id="lp" type="password" autocomplete="current-password" required>
      <div class="row"><button type="submit">دخول</button></div>
    </form>
  </section>

  <div id="panel" class="hidden">
    <section class="card">
      <div class="top"><h2>حالة السيرفر</h2><span class="pill">يعمل</span></div>
      <div class="kv" id="info"></div>
      <div class="row">
        <button id="restart" class="sec" type="button">إعادة تشغيل السيرفر</button>
        <button id="logout" class="sec" type="button">خروج</button>
      </div>
    </section>
    <section class="card" id="licenseCard">
      <div class="top"><h2>ترخيص السيرفر</h2><span class="pill" id="lstate">…</span></div>
      <p id="lmsg" class="muted" style="margin-top:0"></p>
      <div class="kv" id="linfo"></div>
      <form id="licenseForm">
        <label class="f" for="lcode">رمز التفعيل</label>
        <input id="lcode" type="text" class="ltr" placeholder="XXXX-XXXX-XXXX-XXXX" autocomplete="off" maxlength="40">
        <div class="hint">الرمز من إدارة النظام. يُربط بهذا الجهاز ويحتاج اتصالاً بالإنترنت عند التفعيل فقط.</div>
        <div class="row">
          <button type="submit" id="lactivate">تفعيل</button>
          <button type="button" class="sec" id="lcheck">تحقّق الآن</button>
        </div>
      </form>
    </section>
    <form id="settingsForm">
      <div id="groups"></div>
      <div class="card">
        <p class="muted" style="margin-top:0">بعض الإعدادات (المنافذ، الاتصال الآمن، الاسم) تحتاج إعادة تشغيل السيرفر، فتنقطع الأجهزة نحو دقيقة ثم تعود وحدها.</p>
        <button type="submit" id="save">حفظ الإعدادات</button>
      </div>
    </form>
    <section class="card">
      <h2>تغيير كلمة سر السيرفر</h2>
      <form id="pwForm">
        <label class="f" for="p0">كلمة السر الحالية</label>
        <input id="p0" type="password" autocomplete="current-password" required>
        <label class="f" for="p1">كلمة السر الجديدة</label>
        <input id="p1" type="password" autocomplete="new-password" minlength="6" required>
        <label class="f" for="p2">تأكيد الجديدة</label>
        <input id="p2" type="password" autocomplete="new-password" minlength="6" required>
        <div class="row"><button type="submit">تغيير كلمة السر</button></div>
      </form>
    </section>
  </div>
</main>
<script>
(function () {
  var base = '/server-admin/api/';
  var current = {};
  function ${'$'}(id) { return document.getElementById(id); }
  function show(id, on) { ${'$'}(id).classList.toggle('hidden', !on); }
  function say(text, ok) {
    var m = ${'$'}('msg');
    m.textContent = text || '';
    m.className = 'msg' + (text ? (ok ? ' ok' : ' bad') : '');
    if (text) window.scrollTo({ top: 0, behavior: 'smooth' });
  }
  function api(path, body) {
    var opt = { credentials: 'same-origin', headers: {} };
    if (body !== undefined) {
      opt.method = 'POST';
      opt.headers['Content-Type'] = 'application/json';
      opt.headers['X-Azo-Admin'] = '1';
      opt.body = JSON.stringify(body);
    }
    return fetch(base + path, opt).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (j) {
        if (!r.ok) { var e = new Error(j.error || ('خطأ ' + r.status)); e.status = r.status; throw e; }
        return j;
      });
    });
  }
  function el(tag, attrs, text) {
    var e = document.createElement(tag);
    for (var k in (attrs || {})) e.setAttribute(k, attrs[k]);
    if (text != null) e.textContent = text;
    return e;
  }

  function start() {
    ${'$'}('localUrl').textContent = 'http://127.0.0.1:' + (location.protocol === 'http:' ? (location.port || '80') : '8080') + '/server-admin';
    api('state').then(function (s) {
      ['unavailable', 'setup', 'setupRemote', 'login', 'panel'].forEach(function (id) { show(id, false); });
      if (s.platform) ${'$'}('sub').textContent = 'Azo Clinic · ' + s.platform;
      if (!s.available) return show('unavailable', true);
      if (!s.passwordSet) return show(s.local ? 'setup' : 'setupRemote', true);
      if (!s.signedIn) { show('login', true); ${'$'}('lp').focus(); return; }
      loadPanel();
    }).catch(function (e) { say('تعذّر الاتصال بالسيرفر: ' + e.message, false); });
  }

  var lstates = { TRIAL: 'تجريبي', ACTIVE: 'مفعّل', EXPIRED: 'انتهت التجربة', STOPPED: 'موقوف' };
  function showLicense(l) {
    var pill = ${'$'}('lstate');
    pill.textContent = lstates[l.state] || l.state;
    var good = l.state === 'ACTIVE' || l.state === 'TRIAL';
    pill.style.background = good ? '' : 'var(--badbg)';
    pill.style.color = good ? '' : 'var(--bad)';
    ${'$'}('lmsg').textContent = l.message || '';
    var info = ${'$'}('linfo'); info.innerHTML = '';
    function row(label, value, ltr) { if (!value) return; info.appendChild(el('b', null, label)); info.appendChild(el('span', ltr ? { 'class': 'ltr' } : null, value)); }
    row('رقم الجهاز', l.machineId, true);
    row('مرخّص لـ', l.licensedTo);
    row('الرمز', l.code, true);
    if (l.trialEndsAt) row('تنتهي التجربة', new Date(l.trialEndsAt).toLocaleDateString('ar'));
    if (l.lastCheckAt) row('آخر تحقّق', new Date(l.lastCheckAt).toLocaleString('ar'));
    var active = l.state === 'ACTIVE' || l.state === 'STOPPED';
    show('lcode', !active); ${'$'}('lcode').previousElementSibling.classList.toggle('hidden', active);
    ${'$'}('lcode').nextElementSibling.classList.toggle('hidden', active);
    show('lactivate', !active); show('lcheck', active);
  }
  function loadLicense() {
    api('license').then(showLicense).catch(function () { show('licenseCard', false); });
  }

  function loadPanel() {
    loadLicense();
    api('settings').then(function (d) {
      show('login', false); show('setup', false); show('panel', true);
      var info = ${'$'}('info'); info.innerHTML = '';
      info.appendChild(el('b', null, 'النظام')); info.appendChild(el('span', null, d.platform));
      info.appendChild(el('b', null, 'العنوان')); info.appendChild(el('span', { class: 'ltr' }, location.origin));
      d.info.forEach(function (i) { info.appendChild(el('b', null, i.label)); info.appendChild(el('span', null, i.value)); });
      var groups = {}, order = [];
      d.settings.forEach(function (s) { if (!groups[s.group]) { groups[s.group] = []; order.push(s.group); } groups[s.group].push(s); });
      var host = ${'$'}('groups'); host.innerHTML = ''; current = {};
      order.forEach(function (g) {
        var card = el('section', { class: 'card' }); card.appendChild(el('h2', null, g));
        groups[g].forEach(function (s) { card.appendChild(field(s)); });
        host.appendChild(card);
      });
    }).catch(function (e) {
      if (e.status === 401) { show('panel', false); show('login', true); return; }
      say(e.message, false);
    });
  }

  function field(s) {
    current[s.key] = s;
    var id = 'k_' + s.key;
    var wrap = el('div');
    if (s.type === 'bool') {
      var row = el('label', { class: 'sw', for: id });
      var t = el('div'); t.appendChild(el('div', { style: 'font-weight:600' }, s.label));
      if (s.hint) t.appendChild(el('div', { class: 'hint' }, s.hint));
      var cb = el('input', { type: 'checkbox', id: id }); cb.checked = s.value === 'true';
      row.appendChild(t); row.appendChild(cb); wrap.appendChild(row);
      return wrap;
    }
    wrap.appendChild(el('label', { class: 'f', for: id }, s.label));
    var input;
    if (s.type === 'choice') {
      input = el('select', { id: id });
      (s.choices || []).forEach(function (c) { var o = el('option', { value: c.value }, c.label); if (c.value === s.value) o.selected = true; input.appendChild(o); });
    } else if (s.type === 'int') {
      input = el('input', { type: 'number', id: id, inputmode: 'numeric' });
      if (s.min != null) input.min = s.min; if (s.max != null) input.max = s.max;
      input.value = s.value;
    } else if (s.type === 'secret') {
      input = el('input', { type: 'password', id: id, autocomplete: 'new-password', placeholder: s.isSet ? 'محفوظ ••••  (اتركه فارغاً لإبقائه)' : 'غير معيّن' });
    } else {
      input = el('input', { type: 'text', id: id });
      input.value = s.value;
    }
    wrap.appendChild(input);
    if (s.hint) wrap.appendChild(el('div', { class: 'hint' }, s.hint));
    return wrap;
  }

  ${'$'}('loginForm').addEventListener('submit', function (ev) {
    ev.preventDefault(); say('');
    api('login', { password: ${'$'}('lp').value }).then(function () { ${'$'}('lp').value = ''; loadPanel(); })
      .catch(function (e) { say(e.message, false); });
  });

  ${'$'}('setupForm').addEventListener('submit', function (ev) {
    ev.preventDefault(); say('');
    if (${'$'}('s1').value !== ${'$'}('s2').value) return say('كلمتا السر غير متطابقتين.', false);
    api('setup', { password: ${'$'}('s1').value }).then(function () { say('حُفظت كلمة السر.', true); loadPanel(); })
      .catch(function (e) { say(e.message, false); });
  });

  ${'$'}('settingsForm').addEventListener('submit', function (ev) {
    ev.preventDefault(); say('');
    var values = {};
    Object.keys(current).forEach(function (k) {
      var s = current[k], input = ${'$'}('k_' + k);
      if (s.type === 'bool') values[k] = input.checked ? 'true' : 'false';
      else if (s.type === 'secret') { if (input.value) values[k] = input.value; }
      else values[k] = input.value;
    });
    ${'$'}('save').disabled = true;
    api('settings', { values: values }).then(function (r) {
      say(r.message, true);
      if (r.restarting) waitForServer(); else loadPanel();
    }).catch(function (e) { say(e.message, false); }).then(function () { ${'$'}('save').disabled = false; });
  });

  ${'$'}('pwForm').addEventListener('submit', function (ev) {
    ev.preventDefault(); say('');
    if (${'$'}('p1').value !== ${'$'}('p2').value) return say('كلمتا السر الجديدتان غير متطابقتين.', false);
    api('password', { current: ${'$'}('p0').value, password: ${'$'}('p1').value }).then(function () {
      ['p0', 'p1', 'p2'].forEach(function (id) { ${'$'}(id).value = ''; });
      say('تغيّرت كلمة سر السيرفر.', true);
    }).catch(function (e) { say(e.message, false); });
  });

  ${'$'}('licenseForm').addEventListener('submit', function (ev) {
    ev.preventDefault();
    ${'$'}('lactivate').disabled = true;
    api('license/activate', { code: ${'$'}('lcode').value }).then(function (l) {
      ${'$'}('lcode').value = ''; showLicense(l); say('تم تفعيل السيرفر.', true);
    }).catch(function (e) { say(e.message, false); }).then(function () { ${'$'}('lactivate').disabled = false; });
  });
  ${'$'}('lcheck').addEventListener('click', function () {
    api('license/check', {}).then(function (l) { showLicense(l); say(l.message, l.state === 'ACTIVE'); })
      .catch(function (e) { say(e.message, false); });
  });

  ${'$'}('restart').addEventListener('click', function () {
    if (!confirm('إعادة تشغيل السيرفر؟ تنقطع أجهزة العيادة نحو دقيقة ثم تعود.')) return;
    api('restart', {}).then(function () { say('يُعاد تشغيل السيرفر...', true); waitForServer(); })
      .catch(function (e) { say(e.message, false); });
  });

  ${'$'}('logout').addEventListener('click', function () { api('logout', {}).then(start, start); });

  function waitForServer() {
    var tries = 0;
    setTimeout(function poll() {
      tries++;
      fetch('/health', { cache: 'no-store' }).then(function (r) {
        if (!r.ok) throw 0;
        say('عاد السيرفر للعمل.', true); start();
      }).catch(function () {
        if (tries > 90) return say('لم يعد السيرفر بعد. افتح تطبيق السيرفر أو أرسل رسالة التشغيل.', false);
        setTimeout(poll, 2000);
      });
    }, 4000);
  }

  start();
})();
</script>
</body>
</html>"""
