# Tab Host — Server Platform (Kotlin/Ktor)

سيرفر Clean-Architecture مستقل بالكامل عن Android، مخصص لنظام إدارة عيادة تعليمية
لطب الأسنان. يعمل حاليًا فوق Honor Pad X9 كمضيف مؤقت، وقابل للنقل لاحقًا إلى
Mini PC / Linux / VPS دون تغيير جوهري في الكود.

هذا مشروع Gradle **مستقل تمامًا** عن جذر المستودع (`../settings.gradle.kts`
الخاص بتطبيقات Android). شغّله من هذا المجلد مباشرة:

```bash
cd server
gradle build      # يبني ويشغّل كل الاختبارات
gradle :api:run   # يشغّل السيرفر فعليًا (Ctrl+C للإيقاف)
```

## لماذا Gradle build منفصل؟

Ktor 3.x الحالي (المستقر) يتطلب Kotlin 2.x، بينما تطبيقات Android الموجودة في
هذا المستودع (`host-app`/`client-app`/`tv-app` من محادثة سابقة) مثبّتة على
Kotlin 1.9.24 — وGradle لا يسمح بوجود نسختين مختلفتين من نفس الـ plugin id في
نفس الـ build الواحد. هذا الفصل يخدم أيضًا الهدف المعماري نفسه: Server Engine
مستقل حرفيًا، يمكن أخذ مجلد `server/` وحده ونقله لأي جهاز آخر.

## الحالة الحالية: PHASE 1 + PHASE 2

تم تنفيذ ما يلي، ولا شيء غيره:

| الموديول | المسؤولية |
|---|---|
| `:core` | `AppConfig` (تحميل الإعدادات من env vars)، هرمية `AppException` الموحدة، مولّد UUID |
| `:database` | `DataSourceFactory` (HikariCP + SQLite)، `MigrationRunner` مكتوب يدويًا و versioned، `DatabaseFactory` (ربط Exposed) |
| `:identity` | Users/Roles/Permissions (RBAC)، تسجيل الأجهزة، Access+Refresh Tokens، تجزئة كلمات المرور، bootstrap أول admin |
| `:api` | Ktor CIO، ContentNegotiation، StatusPages بصيغة خطأ موحدة، `GET /health`، `/api/v1/auth`، `/api/v1/users`، `/api/v1/roles`، `/api/v1/permissions` |

لا يوجد Patients ولا Appointments بعد — تلك مراحل قادمة (PHASE 3+) بعد
التأكد من ثبات هذا الأساس.

### PHASE 2 — Authentication + RBAC

- **`:identity` موديول واحد يجمع** users/roles/permissions/authentication/
  devices بدل 5 موديولات منفصلة، لأنها bounded context واحدة مترابطة بإحكام؛
  الفصل الداخلي بين الحزم (`user`/`rbac`/`auth`/`device`) يحافظ على وضوح
  الحدود دون تضخيم عدد الـ builds.
- **تسجيل الدخول:** `POST /api/v1/auth/login` (username/password/deviceType)
  يعيد access token (JWT HS256، صلاحيته `TOKEN_EXPIRATION_MINUTES`) و refresh
  token (نص عشوائي، لا علاقة له بـJWT).
- **الصلاحيات ليست مُضمَّنة داخل الـ JWT.** الـ access token يحمل فقط
  `userId`/`username`. كل طلب محمي يعيد استعلام الصلاحيات الفعلية للمستخدم من
  قاعدة البيانات لحظيًا (`RbacRepository.effectivePermissionCodes`) — سحب
  صلاحية من مستخدم يسري فورًا على الطلب التالي، وليس بعد انتهاء صلاحية الـ
  token. هذا قرار أمان متعمّد، ليس سهوًا.
- **Refresh token rotation:** كل استخدام لـ refresh token يُبطله فورًا
  ويصدر واحدًا جديدًا (يُخزَّن فقط SHA-256 hash له، مثل كلمات المرور
  تمامًا — لا يمكن استرجاع القيمة الخام من قاعدة البيانات).
- **Device registration** حاليًا الحد الأدنى الكافي للمصادقة (جدول `devices`
  بسيط يُنشأ سجل جديد فيه مع كل تسجيل دخول). موديول إدارة الأجهزة الكامل
  (PHASE 6) سيوسّع نفس الجدول، لا يستبدله.
- **Permission catalog مزروع بالكامل عبر migration** (`patients.read/create/
  update/delete`، `appointments.read/create/update`، `treatments.create/
  approve`، `users.manage`، `reports.view`) مع دور واحد مبدئي `ADMIN` يملك
  كل الصلاحيات. أي صلاحية أو دور جديد يُضاف عبر API (`POST /api/v1/roles`,
  `POST /api/v1/roles/{id}/permissions`) — **بدون تعديل الكود إطلاقًا**.
- **Admin bootstrap:** إن لم يوجد أي مستخدم عند الإقلاع، يُنشأ حساب
  `admin` تلقائيًا بكلمة مرور من `ADMIN_BOOTSTRAP_PASSWORD` (أو قيمة تطوير
  افتراضية مع تحذير صريح في اللوج). أول عملية يجب أن تكون تغيير كلمة المرور.
- **بوابة أمان عند الإقلاع:** إن كان `ENVIRONMENT` غير `development` وكان
  `JWT_SECRET` أو `ADMIN_BOOTSTRAP_PASSWORD` لا يزالان على القيمة
  الافتراضية غير الآمنة، **يرفض السيرفر البدء** بدل العمل بإعدادات غير آمنة
  بصمت.

## Hardening / Production Readiness (بعد PHASE 2)

طُلب مني تدقيق كامل ("Audit") للمشروع تحضيرًا لتشغيله فعليًا 12 ساعة/يوم على
Honor Pad X9 لخدمة ~10 أجهزة. النتيجة الأهم من التدقيق: **حوالي 60% من طلبات
التصليح تفترض وجود WebSocket/Backup/Android Host (PHASE 6/9/10) — وهذه غير
موجودة في الكود بعد**؛ إصلاحها الآن يعني بناء موديولات جديدة كاملة، وهو ما
طُلب صراحة تجنبه في هذه المهمة. لذلك نفّذت فقط ما هو **تصليح حقيقي على الكود
الموجود** (`:core`/`:database`/`:identity`/`:api`)، والباقي (Android Host
Dashboard، Watchdog، Battery Optimization، WebSocket، Backup/Restore
الفعلي) يبقى بانتظار قرار صريح ببدء تلك المراحل.

### ما تم إصلاحه فعليًا

| # | الإصلاح | التفاصيل |
|---|---|---|
| 1 | **SQLite: WAL + foreign_keys + busy_timeout** | لم تكن مفعّلة إطلاقًا سابقًا. الآن مفعّلة عبر JDBC URL (`?foreign_keys=on&journal_mode=WAL&busy_timeout=5000`) — **تحققت تجريبيًا** بفتح اتصال حقيقي وقراءة كل PRAGMA، وبمحاولة إدراج سجل ابن بمعرّف أب غير موجود (رُفض فعلًا). |
| 2 | **HikariCP tuning** | `connectionTimeout=10s` (فشل واضح بدل انتظار أبدي)، `maxLifetime=0` (لا تدوير للاتصال الوحيد — موصى به من HikariCP نفسها لقواعد بيانات مضمّنة). |
| 3 | **Rate Limiting** | `ktor-server-rate-limit` مثبّت على `/api/v1/auth/*` فقط (10 محاولات/دقيقة افتراضيًا، قابل للتغيير). **تحقق فعلي:** 10 محاولات ناجحة (401 لكلمة مرور خاطئة) ثم 429 من المحاولة 11. |
| 4 | **بوابة أمان الإقلاع أصبحت مُختبرة** | كانت بدون أي اختبار رغم كونها أهم ضابط أمان في المشروع. 4 اختبارات جديدة تغطي: development يتجاوزها دائمًا، production يرفضها بلا JWT_SECRET حقيقي، بلا ADMIN_BOOTSTRAP_PASSWORD حقيقي، وتقبلها عند توفر الاثنين. |
| 5 | **Migration checksum drift detection** | كل migration مطبّق يُخزَّن بصمة SHA-256 لمحتواه؛ إن تغيّر ملف migration بعد تطبيقه، **يرفض السيرفر البدء** بدل تجاهل الفرق بصمت. |
| 6 | **Logging: ملفات + Rotation + Retention** | Logback الآن يكتب لملف (`LOG_DIR`, افتراضي `./logs`) بجانب الـconsole، rotation يومي، `LOG_RETENTION_DAYS` (افتراضي 14) + سقف حجم إجمالي 500MB. `ktor-server-call-logging` كان معتمدًا في build.gradle.kts لكن **غير مُفعّل إطلاقًا** — تم تفعيله الآن (method+path+status فقط، بدون Headers أو أجسام الطلبات، فلا كلمة مرور أو Authorization header تصل السجلات أبدًا). |
| 7 | **حد لحجم جسم الطلب** | `MAX_REQUEST_BODY_BYTES` (افتراضي 1MB) يُرفض بـ `413 PAYLOAD_TOO_LARGE` قبل قراءة الجسم أصلًا. **تحقق فعلي** بجسم متعمَّد الحجم. |
| 8 | **إغلاق نظيف (Graceful Shutdown)** | كان يوقف Ktor فقط بدون إغلاق HikariCP. الآن `ServerHandle.stop()` يغلق الاثنين، مهم خصوصًا مع WAL (checkpoint نظيف). **تحقق فعلي بإرسال SIGTERM لعملية حقيقية** — أكّد السجل `Shutdown completed` ثم `SERVER STOPPED`. |
| 9 | **Storage Monitoring حقيقي** | `/health` الآن يتضمن `storage` (OK/WARNING/CRITICAL_WARNING/CRITICAL حسب 70%/85%/95%) مع used/free/total بالبايت. **تحقق فعلي** على قرص هذه البيئة (كان فعليًا عند 88% → صنّفه صح CRITICAL_WARNING). |
| 10 | **صيغة خطأ أوسع** | إضافة `413 PAYLOAD_TOO_LARGE` و`429 TOO_MANY_REQUESTS` لهرمية `AppException`، ومعالجة خاصة لـ`BadRequestException` (جسم JSON تالف → 400 بدل 500) و`SQLTransientConnectionException` (ازدحام الاتصال الوحيد → 503 `DATABASE_BUSY` بدل 500 عام). |
| 11 | **تحقق كلمة مرور المستخدم** | حد أدنى 8 أحرف عند إنشاء مستخدم (`PASSWORD_TOO_SHORT`)، ورفض اسم مستخدم فارغ. |
| 12 | **إعدادات جديدة قابلة للتغيير بدل قيم ثابتة بالكود** | `SERVER_NAME`, `TIMEZONE` (يُتحقق أنها IANA zone صالحة عند الإقلاع)، `REFRESH_TOKEN_VALIDITY_DAYS` (كانت 30 يومًا ثابتة بالكود)، `LOG_RETENTION_DAYS`, `AUTH_RATE_LIMIT_PER_MINUTE`, `MAX_REQUEST_BODY_BYTES`. |
| 13 | **اختبار تزامن واقعي (10 عملاء)** | 10 coroutines تسجّل دخول متزامنًا فعليًا عبر HTTP حقيقي على نفس السيرفر — **تحقق فعلي**: كل الطلبات نجحت (200)، كل refresh token فريد (لا تكرار/تلف بيانات)، ثم 10 قراءات متزامنة محمية (200 لكلها). |

### ما تم التأكد أنه **سليم مسبقًا** (لا حاجة لإصلاح)

- **لا يوجد `GlobalScope` في أي مكان بالمشروع** (بحث كامل) — Structured
  Concurrency مطبَّق بشكل صحيح فعلًا.
- `runBlocking` الوحيد في الكود يُستخدم مرة واحدة فقط عند bootstrap الإداري
  عند الإقلاع (ليس على مسار الطلبات) — استخدام مبرر وسليم.
- لا SQL Injection (Exposed يستخدم Prepared Statements حصرًا)، لا Path
  Traversal (لا endpoint يتعامل مع مسارات من مدخلات المستخدم بعد).

### لا يزال غير موجود (يحتاج قرارًا صريحًا ببدء مرحلة جديدة)

- **Android Host** كاملًا: Dashboard، Boot auto-start، Foreground Service،
  Battery Optimization warning، Watchdog، زر Restart، عمل السيرفر مستقلًا
  عن الشاشة — **صفر بالمئة موجود** (PHASE 10). بدونه، Honor Pad X9 لا يمكن
  أن "يعمل بدون شاشة/لوحة مفاتيح" كما هو مطلوب — هذا يحتاج بناء تطبيق
  Android حقيقي من الصفر، وليس Hardening لموجود.
- **WebSocket** الحقيقي (Reconnect، heartbeat فعلي، بث تغييرات الحالة
  للأجهزة المتصلة) — PHASE 6، صفر بالمئة موجود.
- **Backup/Restore الفعلي** (جدولة، rotation يومي/أسبوعي، تحقق من صحة
  النسخة، استعادة آمنة) — PHASE 9، صفر بالمئة موجود. `BACKUP_PATH` معرَّف
  في الإعدادات لكن لا شيء يستخدمه بعد.
- **Connected Devices Dashboard** بمعنى heartbeat حي — الموجود حاليًا هو
  سجل واحد بسيط بالجدول `devices` عند كل تسجيل دخول فقط، وليس حالة اتصال
  لحظية.

## القرارات المعمارية المهمة

1. **HikariCP pool بحجم 1 على SQLite.** SQLite لا يتحمل كتابة متزامنة من أكثر
   من اتصال واحد بدون تعقيد إضافي؛ تثبيت الـpool على 1 يتفادى أخطاء
   "database is locked" من البداية. هذا الرقم يُرفع عند الانتقال لاحقًا إلى
   PostgreSQL — بقية الكود (الـRepositories عبر Exposed) لا يتغير.

2. **Migrations مكتوبة يدويًا وليس عبر Flyway.** دعم Flyway لـSQLite تاريخيًا
   غير مستقر بين الإصدارات؛ Runner بسيط (جدول `schema_migrations` + تنفيذ كل
   ملف `Vn__اسم.sql` داخل transaction واحدة) كافٍ تمامًا لهذه المرحلة ومفهوم
   بالكامل. كل migration جديد = سطر واحد في `Migrations.kt` + ملف `.sql` جديد.

3. **Exposed 1.5.0 غيّر مساحة الأسماء إلى `org.jetbrains.exposed.v1.*`**
   (مثلاً `org.jetbrains.exposed.v1.jdbc.Database` وليس
   `org.jetbrains.exposed.sql.Database` كما في الإصدارات القديمة 0.4x/0.5x).
   مهم لأي كود مستقبلي يستخدم Exposed مباشرة (الـRepositories في PHASE 2+).

4. **`startServer()` بدون حجب (non-blocking)، ومنفصل عن `main()`.**
   `main()` هو نقطة الدخول للتشغيل كعملية JVM مستقلة فقط. تطبيق Android Host
   المستقبلي (PHASE 10) لن يستدعي `main()` إطلاقًا — سيضيف هذا الموديول
   كمكتبة (dependency) ويستدعي `startServer(config)` مباشرة من داخل
   Foreground Service خاص به، فيبقى الـEngine خاليًا تمامًا من أي كود يخص
   Android.

5. **صيغة الخطأ الموحدة** `{"success":false,"error":{"code":"...","message":"..."}}`
   مطبّقة عبر `StatusPages` لكل استثناء غير متوقع أيضًا (لا Stack Trace يصل
   للعميل أبدًا؛ يُسجَّل كاملاً في اللوج فقط).

## الإعدادات (Environment Variables)

كلها اختيارية ولها قيم افتراضية آمنة للتطوير المحلي:

| المتغير | الافتراضي | الوصف |
|---|---|---|
| `ENVIRONMENT` | `development` | أي قيمة غير `development` تُفعّل بوابة الأمان عند الإقلاع |
| `SERVER_NAME` | `Tab Host Clinic Server` | اسم تعريفي للسيرفر (يظهر في اللوج) |
| `SERVER_HOST` | `0.0.0.0` | عنوان الربط |
| `SERVER_PORT` | `8080` | المنفذ |
| `TIMEZONE` | `Asia/Baghdad` | يُتحقق أنها منطقة IANA صالحة عند الإقلاع (وإلا رفض فوري) |
| `DATABASE_PATH` | `./data/tabhost.db` | مسار ملف SQLite |
| `BACKUP_PATH` | `./backups` | مسار النسخ الاحتياطي (يُستخدم من PHASE 9 — غير مُستخدم بعد) |
| `JWT_SECRET` | قيمة تطوير غير آمنة | **إلزامي التعيين صراحة خارج `development`** — وإلا يرفض السيرفر البدء |
| `TOKEN_EXPIRATION_MINUTES` | `15` | مدة صلاحية access token بالدقائق |
| `REFRESH_TOKEN_VALIDITY_DAYS` | `30` | مدة صلاحية refresh token بالأيام |
| `ADMIN_BOOTSTRAP_PASSWORD` | قيمة تطوير غير آمنة | كلمة مرور أول حساب admin يُنشأ تلقائيًا؛ **إلزامي التعيين صراحة خارج `development`** |
| `LOG_LEVEL` | `INFO` | مستوى Logback |
| `LOG_DIR` | `./logs` | مجلد ملفات اللوج (rotation يومي) |
| `LOG_RETENTION_DAYS` | `14` | كم يومًا تُحفظ ملفات اللوج قبل حذفها |
| `AUTH_RATE_LIMIT_PER_MINUTE` | `10` | حد محاولات `/api/v1/auth/*` لكل دقيقة لكل عنوان IP |
| `MAX_REQUEST_BODY_BYTES` | `1048576` (1MB) | أي جسم طلب أكبر يُرفض بـ413 قبل قراءته |

## نقاط الـ API الحالية

| Method | المسار | الحماية |
|---|---|---|
| GET | `/health` | عام |
| GET | `/api/v1/ping` | عام |
| POST | `/api/v1/auth/login` | عام |
| POST | `/api/v1/auth/refresh` | عام (يتطلب refresh token صالح) |
| POST | `/api/v1/auth/logout` | عام (idempotent) |
| GET, POST | `/api/v1/users` | `users.manage` |
| GET, POST | `/api/v1/roles` | `users.manage` |
| POST | `/api/v1/roles/{id}/permissions` | `users.manage` |
| GET | `/api/v1/permissions` | `users.manage` |

## التحقق الذي تم فعليًا (ليس افتراضًا)

- `gradle build` من جذر `server/` — **ناجح**، **51 اختبارًا** (unit + migration
  + pragma/foreign-key verification + repository tests على SQLite حقيقي +
  API integration عبر `testApplication` + concurrency + rate-limit + body-size)،
  **صفر إخفاقات**.
- شغّلت السيرفر كعملية JVM حقيقية (وليس test) ثلاث مرات منفصلة وتحققت بـ
  `curl`/`ps`/`kill` فعليًا من: تسلسل تسجيل الدخول والصلاحيات والـRBAC
  الكامل (سيناريو PHASE 2)، وجود ملفي `-wal`/`-shm` (WAL فعليًا)، رقم
  storage حقيقي من قرص هذه البيئة نفسها، حد rate limit بالضبط (10 ثم 429)،
  إغلاق نظيف حقيقي عبر `SIGTERM` (سجل `Shutdown completed` ثم
  `SERVER STOPPED`)، وملف لوج فعلي يُكتب بجانب الـconsole.
- إصدارات كل مكتبة تم التحقق منها مباشرة من Maven Central metadata (وليس
  تخمينًا أو بحثًا فقط): Kotlin 2.4.20، Ktor 3.5.2 (منها `ktor-server-rate-limit`)،
  Exposed 1.5.0، kotlinx-coroutines 1.11.0، kotlinx-serialization 1.11.0،
  HikariCP 7.1.0، sqlite-jdbc 3.53.4.0، logback-classic 1.6.3، slf4j-api
  2.0.19، bcrypt 0.10.2، java-jwt 4.6.1.

## هل النظام جاهز للتشغيل اليومي الفعلي في العيادة؟

**جزئيًا.** الـ**API نفسه** (تسجيل الدخول، الصلاحيات، قاعدة البيانات، الأخطاء،
اللوج، حماية DoS الأساسية) أصبح بمعايير إنتاج حقيقية ومُختبر تحت تزامن واقعي.
لكن **لا يمكن اعتباره "جاهزًا للعيادة" فعليًا** حتى تُبنى البنية التي تجعل
Honor Pad X9 يعمل كخادم فعلي بلا تدخل يومي:

1. **Android Host (PHASE 10)** — بدونه، لا توجد طريقة لتشغيل هذا السيرفر على
   Honor Pad X9 دون Termux أصلًا (JVM قياسي لا يعمل مستقلًا على أندرويد إلا
   داخل تطبيق حقيقي)، ولا Boot auto-start، ولا Dashboard، ولا Watchdog.
   **هذه أهم فجوة متبقية ولا بديل عنها.**
2. **Backup/Restore (PHASE 9)** — بدونه، فقدان الجهاز أو تلف القرص يعني فقدان
   كل بيانات العيادة نهائيًا.
3. **WebSocket (PHASE 6)** — غير حرج لتشغيل REST الحالي، لكن مطلوب لاحقًا
   لتحديثات حالة الكراسي/الأجهزة الحية.

## نقاط تحتاج تدخلًا يدويًا على Honor Pad X9 (عند وصولنا لتلك المرحلة)

- تعطيل Battery Optimization لتطبيق Android Host يدويًا من إعدادات النظام
  (Android لا يسمح ببرمجة هذا كليًا من داخل التطبيق).
- منح صلاحية "Display over other apps" أو ما يعادلها إن احتاج الـDashboard
  البقاء ظاهرًا.
- تفعيل "Start on boot" إن كان مصنّع Honor يضيف طبقة تحكم إضافية فوق أندرويد
  القياسي لإدارة التطبيقات التي تُشغَّل عند الإقلاع.

## القادم

القرار مطلوب منك: هل ننتقل الآن لبناء **Android Host (PHASE 10)** فعليًا
(الخطوة الوحيدة التي تُشغّل هذا كله على Honor Pad X9 بلا شاشة/لوحة مفاتيح)،
أم PHASE 3 (Patients + Medical History + Health Safety Check) كما كان
مخطَّطًا أصلًا؟
