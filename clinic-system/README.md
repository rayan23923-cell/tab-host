# Clinic System Server (Kotlin/Ktor)

سيرفر Kotlin/Ktor مستقل بالكامل، الهدف منه استبدال **Firebase/Firestore** كـ backend
لتطبيق **mikrotik_manager** (تطبيق Flutter حقيقي لإدارة عيادة أسنان — الاسم قديم/مضلِّل،
لكنه فعليًا نظام عيادة متكامل: مرضى، صيدلية، مختبر، أشعة، تجميل، مالية، طوابير، وصفات،
طباعة، وإدارة أجهزة Mikrotik/hotspot). تسجيل الدخول وإدارة كل البيانات يفترض أن تمر من
هنا بدل Firestore مباشرة.

هذا **مشروع منفصل تمامًا** عن `server/` الموجود في هذا المستودع (سيرفر العيادة
التعليمية لطب الأسنان من محادثة سابقة) — لا مشاركة كود، ولا build مشترك. الاثنان
موجودان جنبًا إلى جنب فقط لأنهما في نفس المستودع.

```bash
cd clinic-system
gradle build      # يبني ويشغّل كل الاختبارات
gradle :api:run   # يشغّل السيرفر فعليًا (Ctrl+C للإيقاف)
```

## لماذا هذا المشروع منفصل عن `server/`؟

طُلب صراحة إبقاء هذا العمل مشروعًا مستقلاً تمامًا عن `server/` (سؤال تأكيد مباشر
أُجيب بـ"نعم، مشروع منفصل تمامًا"). عمليًا هذا يعني: `settings.gradle.kts` build
منفصل بالكامل (تمامًا كما `server/` منفصل عن جذر تطبيقات Android)، ومساحة أسماء
حزم مختلفة (`com.clinicsystem.*` بدل `com.tabhost.server.*`) حتى لا يلتبس الكودان
رغم تشابه المعمارية.

## النطاق الحالي: الأساس (Auth + Clinics + Users + Patients)

طُلب صراحة البدء بهذا النطاق أولاً بدل بناء كل الـ~30 domain الموجودة في تطبيق
Flutter دفعة واحدة (صيدلية، مختبر، أشعة، تجميل، مالية، طوابير، وصفات، mikrotik...).
كل موديول جديد يُضاف بنفس الطريقة (migration جديد + repository + routes) دون تغيير
جوهري في هذا الأساس.

| الموديول | المسؤولية |
|---|---|
| `:core` | `AppConfig`، هرمية `AppException` الموحدة، مولّد UUID |
| `:database` | `DataSourceFactory` (HikariCP + SQLite WAL)، `MigrationRunner` (versioned، بصمة SHA-256 لكل migration) |
| `:identity` | `Clinic` (المستأجِر/Tenant)، `ClinicUser` (حساب موظف، بصلاحيات مباشرة عليه)، JWT، bcrypt، refresh tokens |
| `:patients` | سجل المريض، مُقيَّد بـ`clinicId` |
| `:api` | Ktor CIO، `GET /health`، `/api/v1/auth`، `/api/v1/clinics`، `/api/v1/clinics/{id}/users`، `/api/v1/clinics/{id}/patients` |

## كيف يتطابق هذا مع تطبيق Flutter (mikrotik_manager) فعليًا

قرأت الكود الفعلي لتطبيق Flutter (`lib/services/firestore_service.dart`,
`firebase_sync_service.dart`, `local_db_service.dart`, `lib/models/*.dart`,
`lib/providers/permission_provider.dart`) قبل تصميم أي شيء هنا. أهم ما وجدته:

- **التطبيق حاليًا "عميل Firestore عام" أكثر من كونه عميل REST نموذجي.** كل
  provider يستدعي عمليًا نفس أربع دوال عامة على `FirebaseSyncService`:
  `syncData(collection, id, data)`، `fetchCollection(collection, clinicId)`،
  `deleteData(collection, id)`، و`getCollectionStream(collection, clinicId)` —
  عبر أكثر من 20 مجموعة (`users`, `patients`, `xray_requests`, `lab_requests`,
  `pharmacy_drugs`, ...)، كل سجل عبارة عن JSON خام تقريبًا. تم اختيار (بطلب
  صريح) بناء `:api` هذه على **نفس أسلوب `server/`**: endpoints مُقنَّنة ومتخصصة
  لكل domain (`/api/v1/clinics/{id}/patients` وليس `/collections/patients/{id}`
  عام) — أكثر أمانًا وأوضح، لكنه يعني أن كود Flutter نفسه سيحتاج تعديلاً لاحقًا
  ليستخدم HTTP بدل Firestore SDK مباشرة (مرحلة قادمة، غير مطلوبة الآن).
- **`ClinicUser.permissions` قائمة نصوص حرة مباشرة على المستخدم** (مثل
  `["patients", "queue", "notes"]`)، وليست جدول Role/Permission منفصل يُشارَك
  بين المستخدمين. `:identity` هنا يطابق هذا **تمامًا**: عمود `permissions_csv`
  على `clinic_users` مباشرة، بلا جدول وسيط — لأن العميل نفسه لا يتعامل معها إلا
  هكذا، وأي تصميم آخر كان سيكون تعقيدًا لا يحتاجه أحد. `UserRole` نفس القيم
  التسع من enum Dart (`admin, doctor, reception, accountant, pharmacist,
  laboratory, cosmetic, xrayTechnician, dentist`) حرفيًا.
- **`Patient` في Flutter سجل شبه-JSON بالكامل**: حقول ديموغرافية بسيطة بجانب
  خرائط متداخلة عميقة (`dentalChart`, `dentalSurfaces`, `surfaceStatuses`,
  `radiographTags`, `toothDoctors`) وقوائم كائنات مركّبة (`anamnesis`,
  `treatmentPlans`, `ratings`, `followUps`) — بلا أي نمط وصول علائقي (لا أحد
  يستعلم "كل المرضى الذين لديهم سن 11 مصاب" مثلاً؛ الوصول الوحيد هو "حمّل كل
  ملف مريض واحد كاملاً"). **القرار المعماري المتعمّد هنا:** حقول نمطية
  (typed columns) للبيانات الديموغرافية/الإدارية التي تحتاج فلترة أو RBAC، وعمود
  JSON واحد (`clinical_data_json`) لكل ما تبقّى — نفس ما يفعله التطبيق بالضبط
  في قاعدته المحلية (`local_db_service.dart` يخزّن `jsonContent` كعمود واحد
  لكل جدول عمليًا). هذا ليس تراجعًا عن التطبيع (normalization) بل مطابقة
  متعمَّدة لواقع البيانات.
- **كلمات المرور كانت نص صريح في التطبيق الأصلي.** `ClinicUser.password` و
  `Clinic.adminPassword` يُقارَنان مباشرة كنص في `PermissionProvider`/
  `AuthService` (Dart) — تعليق واحد فقط "`// Will be hashed`" على `Clinic`
  لم يُنفَّذ فعليًا. **هذا السيرفر لا يكرر هذا الخطأ إطلاقًا**: bcrypt (cost 12)
  لكل كلمة مرور، ولا قيمة خام تُخزَّن أو تُسجَّل أبدًا — تحسين أمني متعمّد على
  الأصل، ليس مجرد نسخ.
- **`Clinic` في Flutter يخزّن `adminEmail`/`adminPassword` مباشرة على كائن
  العيادة نفسه**، منفصلاً تمامًا عن قائمة `ClinicUser`. هنا **لا يوجد ازدواج**:
  مدير العيادة هو ببساطة أول `ClinicUser` بدور `ADMIN` تابع لها — مصدر واحد
  للحقيقة لكلمات المرور، بدل نسختين قد تتضاربان.
- **تسجيل الدخول بالبريد الإلكتروني وليس اسم المستخدم**، لأن `email` هو ما
  كان يُستخدم فعليًا كهوية Firebase Auth في التطبيق الأصلي، وهو فريد عالميًا في
  هذا التصميم — يغني عن الحاجة لمعرفة `clinicId` مسبقًا لتسجيل الدخول.
- **`main_clinic` كمعرّف افتراضي للعيادة الأولى** يطابق حرفيًا القيمة الافتراضية
  المكتوبة بالكود في نماذج Flutter (`ClinicUser.clinicId`/`Patient.clinicId`
  كلاهما `'main_clinic'` افتراضيًا) — عميل Flutter مُوجَّه لسيرفر جديد بلا أي
  إعداد إضافي سيجد نفسه في نفس المستأجِر الافتراضي فورًا.
- **الصلاحيات الفائقة (`isSuperAdmin`) والدخول لعيادة أخرى** (`enterClinic`/
  `exitClinic` في `PermissionProvider`) لهما مقابل مباشر هنا:
  `requireClinicAccess` يسمح دائمًا لـ`isSuperAdmin` بأي `clinicId`، ويرفض غير
  ذلك إن لم يطابق عيادة المستخدم نفسه.

## القرارات المعمارية المهمة

1. **Auth بالبريد الإلكتروني، ولا صلاحيات داخل الـ JWT.** الـ access token يحمل
   فقط `userId`/`clinicId`/`isSuperAdmin`. كل طلب محمي يُعيد تحميل صف
   `ClinicUser` كاملاً من قاعدة البيانات (`requirePermission`/`requireSuperAdmin`)
   قبل أي قرار — تعطيل حساب أو سحب صلاحية يسري فورًا على الطلب التالي، تمامًا
   كمبدأ `server/` نفسه.
2. **لا جدول Role/Permission وسيط.** `permissions` مخزَّنة كنص مفصول بفواصل
   مباشرة على `clinic_users` (نفس أسلوب `medical_flags` في `server/`) — مطابقة
   متعمَّدة لشكل بيانات العميل الفعلي، وليس قصورًا في التصميم.
3. **`clinicId` نص عادي في جدول `patients`، وليس Foreign Key** إلى `clinics` —
   موديول `:patients` يعتمد فقط على `:core`/`:database`، أبدًا على `:identity`،
   فلا يتشابك الـ bounded contexts معماريًا (نفس قاعدة `audit_logs` في `server/`).
4. **JSON blob واحد للبيانات السريرية المتداخلة.** راجع القسم أعلاه — قرار
   متعمَّد وموثَّق، وليس اختصارًا.
5. **`MigrationRunner` يُزيل تعليقات `-- ...` قبل التقسيم على الفاصلة المنقوطة
   من اليوم الأول.** هذا درس مُستقى مباشرة من باگ حقيقي وُجِد أثناء بناء PHASE 3
   في `server/`: فاصلة منقوطة داخل تعليق SQL جعلت `sqlite-jdbc` يرمي خطأ مُضلِّل
   ("prepared statement has been finalized"). تم بناء الإصلاح في `MigrationRunner`
   منذ البداية هنا بدل انتظار تكراره، ويوجد اختبار انحدار مخصص له
   (`MigrationRunnerTest`).

## الإعدادات (Environment Variables)

| المتغير | الافتراضي | الوصف |
|---|---|---|
| `ENVIRONMENT` | `development` | أي قيمة غيرها تُفعّل بوابة أمان الإقلاع |
| `SERVER_HOST` / `SERVER_PORT` | `0.0.0.0` / `8080` | عنوان/منفذ الربط |
| `TIMEZONE` | `Asia/Baghdad` | يُتحقق أنها IANA zone صالحة عند الإقلاع |
| `DATABASE_PATH` | `./data/clinicsystem.db` | مسار ملف SQLite |
| `JDBC_DRIVER_CLASS_NAME` | `org.sqlite.JDBC` | راجع `clinic-host/README.md` — يُستبدل بـ `org.sqldroid.SQLDroidDriver` عند التشغيل داخل تطبيق أندرويد لأن سائق xerial لا يعمل هناك |
| `JWT_SECRET` | قيمة تطوير غير آمنة | **إلزامي التعيين صراحة خارج `development`** |
| `TOKEN_EXPIRATION_MINUTES` | `15` | صلاحية access token |
| `REFRESH_TOKEN_VALIDITY_DAYS` | `30` | صلاحية refresh token |
| `ADMIN_BOOTSTRAP_EMAIL` | `admin@clinic.local` | بريد أول حساب super-admin يُنشأ تلقائيًا |
| `ADMIN_BOOTSTRAP_PASSWORD` | قيمة تطوير غير آمنة | **إلزامي التعيين صراحة خارج `development`** |
| `AUTH_RATE_LIMIT_PER_MINUTE` | `10` | حد محاولات `/api/v1/auth/*` لكل دقيقة لكل IP |
| `MAX_REQUEST_BODY_BYTES` | `1048576` (1MB) | حد حجم جسم الطلب |
| `LOG_DIR` / `LOG_RETENTION_DAYS` | `./logs` / `14` | ملفات اللوج (rotation يومي) |

## نقاط الـ API الحالية

| Method | المسار | الحماية |
|---|---|---|
| GET | `/health` | عام |
| GET | `/api/v1/ping` | عام |
| POST | `/api/v1/auth/login` | عام (بريد + كلمة مرور) |
| POST | `/api/v1/auth/refresh` | عام (يتطلب refresh token صالح) |
| POST | `/api/v1/auth/logout` | عام (idempotent) |
| GET, POST | `/api/v1/clinics` | super-admin فقط |
| GET, PUT | `/api/v1/clinics/{id}` | مالك العيادة (admin) أو super-admin |
| GET, POST | `/api/v1/clinics/{id}/users` | صلاحية `system_users` + نفس العيادة (أو super-admin) |
| GET, PUT | `/api/v1/clinics/{id}/users/{userId}` | نفس ما سبق |
| GET, POST | `/api/v1/clinics/{id}/patients` | صلاحية `patients` + نفس العيادة (أو super-admin) |
| GET, PUT | `/api/v1/clinics/{id}/patients/{patientId}` | نفس ما سبق |
| GET, POST | `/api/v1/clinics/{id}/prescriptions` | صلاحية `prescription` + نفس العيادة (أو super-admin) |
| GET | `/api/v1/clinics/{id}/prescriptions/{id}` | نفس ما سبق |
| PUT | `/api/v1/clinics/{id}/prescriptions/{id}/status` | نفس ما سبق |
| DELETE | `/api/v1/clinics/{id}/prescriptions/{id}` | نفس ما سبق |

## التحقق الذي تم فعليًا

- `gradle clean build` من جذر `clinic-system/` — **ناجح**، **49 اختبارًا** عبر
  كل الموديولات الخمسة (unit + migration + repository tests على SQLite حقيقي +
  API integration عبر `testApplication` + rate-limit + عزل بين العيادات +
  صلاحيات super-admin)، **صفر إخفاقات**.
- سيناريو حقيقي كامل على سيرفر فعلي عبر `curl`: تسجيل دخول super-admin
  الافتراضي → إنشاء عيادة جديدة وربط admin بها → تسجيل دخول ذلك الـadmin →
  إنشاء موظف استقبال بصلاحيات محددة → إنشاء مريض → تحديثه ببيانات سريرية
  متداخلة (`clinicalData`) والتأكد من عودتها **مطابقة تمامًا** → التأكد أن
  عيادة أخرى **لا تستطيع** الوصول لهذا المريض (404) وأن مدير تلك العيادة
  **لا يستطيع** الوصول لعيادة غيره (403) → إغلاق نظيف عبر `SIGTERM`.
- كل إصدارات المكتبات مطابقة لما تم التحقق منه مسبقًا فعليًا في مشروع `server/`
  (Kotlin 2.4.20، Ktor 3.5.2، Exposed 1.5.0، HikariCP 7.1.0، sqlite-jdbc
  3.53.4.0، bcrypt 0.10.2، java-jwt 4.6.1، logback 1.6.3) — لا تخمين، فقط
  إعادة استخدام لقيم تم التحقق منها من Maven Central سابقًا.

## تحديث: عميل Flutter الآن موجود ومربوط (Auth + Patients)

كود Flutter (`mikrotik_manager` الأصلي، حزمة Dart باسم `azo_clinic`) مُنسوخ الآن إلى
`../clinic-app/` في هذا المستودع، ومُعدَّل ليستخدم هذا الـ API فعليًا بدل Firestore
**لتسجيل الدخول وبيانات المرضى فقط** — كل موديول آخر (صيدلية/مختبر/أشعة/تجميل/...) ما
زال يعتمد Firestore لأن لا backend له بعد. التفاصيل الكاملة (الملفات المعدَّلة، القيود
المعروفة، وأهمها: لا Flutter/Dart SDK كان متاحًا في البيئة التي كتبت هذا التعديل، فلم
يُشغَّل `flutter analyze`/`flutter pub get` عليه فعليًا) موثّقة في
`clinic-app/CLINIC_SYSTEM_INTEGRATION.md`.

تعديل صغير لحقه هنا بسبب هذا الربط: `POST /clinics/{id}/patients` أصبح يقبل `id`
اختياريًا في الطلب — عميل Flutter يولّد UUID للمريض محليًا *قبل* أي مزامنة، فلا بد أن
يقبله السيرفر كما هو بدل توليد واحد جديد مختلف.

## تحديث: موديول `:prescriptions` (Domain الثاني بعد المرضى)

نفس نمط `:patients` بالضبط: جدول واحد بحقول مكتوبة النوع لكل ما هو بسيط (المريض،
الطبيب الطالب، الحالة، التاريخ...) وحقل JSON واحد مبهم (`drugsJson`) لقائمة
`Drug` كما يجمّعها عميل Flutter فعلاً محليًا — لا يُستعلَم داخله أبدًا على السيرفر.
صلاحية `prescription` تطابق ما يستخدمه Flutter فعليًا (`permission_constants.dart`).
6 اختبارات خدمة + اختبارا مسار (route) integration جديدة، كلها ضمن نفس
`gradle build` الناجح. عميل Flutter (`PrescriptionHistoryProvider`) مربوط بها الآن
بدل Firestore، بنفس أسلوب `PatientProvider`: كاش محلي عبر `SharedPreferences`
كخط رجعة، والسيرفر هو مصدر الحقيقة عند توفر الاتصال.

## تحديث: `clinic-host/` — تطبيق أندرويد يستضيف هذا السيرفر فعليًا

`../clinic-host/` تطبيق أندرويد جديد مستقل (Gradle composite build عبر
`includeBuild("../clinic-system")`) يشغّل `startServer(config)` من موديول `:api`
هذا داخل Foreground Service على تابلت العيادة نفسه، بدل تشغيل هذا السيرفر على
جهاز JVM منفصل. استلزم ذلك تعديلاً واحدًا هنا: `AppConfig.jdbcDriverClassName`
(افتراضيًا `org.sqlite.JDBC` كما كان، فلا يتأثر أي نشر JVM حالي) لأن سائق
xerial's sqlite-jdbc الافتراضي لا يعمل على Android — التفاصيل والمخاطر غير
المتحقق منها بعد (لا بيئة أندرويد فعلية توفّرت لاختبارها) في
`clinic-host/README.md`.

## القادم (لم يُبنَ بعد، بانتظار قرار)

- بقية الـ~28 domain المتبقية في التطبيق: صيدلية، مختبر، أشعة، تجميل، مالية
  (تكاليف/مصاريف)، طوابير، ملاحظات، مهام، طباعة/تذاكر، وإدارة أجهزة
  Mikrotik/hotspot — كل واحدة تُضاف كموديول جديد بنفس نمط `:patients`/`:prescriptions`
  عند الحاجة؛ التفاصيل والترتيب المقترح في خطة `clinic-plan.html` المنشورة.
- Audit logging (مثل `server/`) للتعديلات على سجلات المرضى/الوصفات — لم يُبنَ في
  هذا التمرير عمدًا، لكنه إضافة طبيعية تالية.
- التحقق الفعلي من `clinic-host/` على جهاز أندرويد حقيقي (خصوصًا سائق SQLDroid) —
  لم يتوفر SDK/محاكي أندرويد في البيئة التي كتبت هذا المشروع.
