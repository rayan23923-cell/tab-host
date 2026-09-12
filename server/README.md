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
| `SERVER_HOST` | `0.0.0.0` | عنوان الربط |
| `SERVER_PORT` | `8080` | المنفذ |
| `DATABASE_PATH` | `./data/tabhost.db` | مسار ملف SQLite |
| `BACKUP_PATH` | `./backups` | مسار النسخ الاحتياطي (يُستخدم من PHASE 9) |
| `JWT_SECRET` | قيمة تطوير غير آمنة | **إلزامي التعيين صراحة خارج `development`** — وإلا يرفض السيرفر البدء |
| `TOKEN_EXPIRATION_MINUTES` | `15` | مدة صلاحية access token بالدقائق |
| `ADMIN_BOOTSTRAP_PASSWORD` | قيمة تطوير غير آمنة | كلمة مرور أول حساب admin يُنشأ تلقائيًا؛ **إلزامي التعيين صراحة خارج `development`** |
| `LOG_LEVEL` | `INFO` | مستوى Logback |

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

- `gradle build` من جذر `server/` — **ناجح**، **31 اختبارًا** (unit + migration
  + repository tests على SQLite حقيقي + API integration عبر `testApplication`)،
  صفر إخفاقات.
- تشغيل فعلي للسيرفر مرتين (`gradle :api:run`) وضرب كل النقاط أعلاه عبر
  `curl` حقيقي بسيناريو متكامل: تسجيل دخول admin المزروع تلقائيًا → إنشاء
  دور `RECEPTIONIST` جديد → منحه صلاحية `appointments.read` عبر API → إنشاء
  مستخدم بذلك الدور → تسجيل دخوله → تأكيد حصوله على `403 FORBIDDEN` عند
  محاولة الوصول لنقطة تتطلب `users.manage` (صلاحية لم يُمنحها) → تدوير
  refresh token وتأكيد رفض استخدام النسخة القديمة → logout.
- إصدارات كل مكتبة تم التحقق منها مباشرة من Maven Central metadata (وليس
  تخمينًا أو بحثًا فقط): Kotlin 2.4.20، Ktor 3.5.2، Exposed 1.5.0،
  kotlinx-coroutines 1.11.0، kotlinx-serialization 1.11.0، HikariCP 7.1.0،
  sqlite-jdbc 3.53.4.0، logback-classic 1.6.3، slf4j-api 2.0.19، bcrypt
  0.10.2، java-jwt 4.6.1.

## القادم

PHASE 3: Patients + Medical History + Health Safety Check.
