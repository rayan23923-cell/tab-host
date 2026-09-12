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

## الحالة الحالية: PHASE 1 فقط

تم تنفيذ ما يلي، ولا شيء غيره:

| الموديول | المسؤولية |
|---|---|
| `:core` | `AppConfig` (تحميل الإعدادات من env vars)، هرمية `AppException` الموحدة، مولّد UUID |
| `:database` | `DataSourceFactory` (HikariCP + SQLite)، `MigrationRunner` مكتوب يدويًا و versioned، `DatabaseFactory` (ربط Exposed) |
| `:api` | Ktor CIO، ContentNegotiation، StatusPages بصيغة خطأ موحدة، `GET /health`، هيكل `/api/v1` فارغ |

لا يوجد Authentication ولا Users ولا Patients بعد — تلك مراحل قادمة (PHASE
2+) بعد التأكد من ثبات هذا الأساس.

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
| `SERVER_HOST` | `0.0.0.0` | عنوان الربط |
| `SERVER_PORT` | `8080` | المنفذ |
| `DATABASE_PATH` | `./data/tabhost.db` | مسار ملف SQLite |
| `BACKUP_PATH` | `./backups` | مسار النسخ الاحتياطي (يُستخدم من PHASE 9) |
| `JWT_SECRET` | قيمة تطوير غير آمنة | **يجب تعيينه صراحة في أي بيئة غير محلية** (يُستخدم من PHASE 2) |
| `TOKEN_EXPIRATION_MINUTES` | `15` | (يُستخدم من PHASE 2) |
| `LOG_LEVEL` | `INFO` | مستوى Logback |

## التحقق الذي تم فعليًا (ليس افتراضًا)

- `gradle build` من جذر `server/` — **ناجح**، 10 اختبارات (unit + migration +
  API integration عبر `testApplication`)، صفر إخفاقات.
- تشغيل فعلي للسيرفر (`gradle :api:run`) مع ضرب النقاط التالية عبر `curl`
  حقيقي:
  - `GET /health` → `200 {"server":"UP","database":"UP"}`
  - `GET /api/v1/ping` → `200 {"success":true,"message":"pong"}`
  - `GET /does-not-exist` → `404` بصيغة الخطأ الموحدة
- إصدارات كل مكتبة تم التحقق منها مباشرة من Maven Central metadata (وليس
  تخمينًا أو بحثًا فقط): Kotlin 2.4.20، Ktor 3.5.2، Exposed 1.5.0،
  kotlinx-coroutines 1.11.0، kotlinx-serialization 1.11.0، HikariCP 7.1.0،
  sqlite-jdbc 3.53.4.0، logback-classic 1.6.3، slf4j-api 2.0.19.

## القادم (لا يبدأ إلا بعد موافقتك)

PHASE 2: Authentication (Login/Access+Refresh Token/Logout/Device
registration) + Users/Roles/Permissions (RBAC ديناميكي غير hard-coded).
