# Clinic System Server (Kotlin/Ktor)

سيرفر Kotlin/Ktor مستقل بالكامل، الهدف منه استبدال **Firebase/Firestore** كـ backend
لتطبيق **mikrotik_manager** (تطبيق Flutter حقيقي لإدارة عيادة أسنان — الاسم قديم/مضلِّل،
لكنه فعليًا نظام عيادة متكامل: مرضى، صيدلية، مختبر، أشعة، تجميل، مالية، طوابير، وصفات،
وطباعة). تسجيل الدخول وإدارة كل البيانات يفترض أن تمر من هنا بدل Firestore مباشرة —
تكامل Mikrotik/الراوتر (اتصال بالراوتر، إدارة الهوتسبوت) كان بنية تحتية موروثة من نفس
تلك الحقبة، وحُذف بالكامل من عميل Flutter (`clinic-app/`)، فلا داعي لبناء مقابل له هنا.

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
Flutter دفعة واحدة (صيدلية، مختبر، أشعة، تجميل، مالية، طوابير، وصفات...). ملاحظة: تكامل
Mikrotik/الراوتر الذي كان من ضمن تلك الـ~30 وقتها حُذف لاحقًا بالكامل من التطبيق (انظر
"القادم" أدناه) فلم يعد جزءًا من هذا النطاق أصلًا.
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
| `WEB_UI_PATH` | (فارغ) | مجلد نسخة ويب من `clinic-app` (ناتج `flutter build web`) يُقدَّم على `/`؛ إن لم يُعيَّن تُقدَّم النسخة المضمّنة داخل السيرفر إن وُجدت — راجع «واجهة الويب» أدناه |

## نقاط الـ API الحالية

| Method | المسار | الحماية |
|---|---|---|
| GET | `/health` | عام |
| GET | `/api/v1/ping` | عام |
| POST | `/api/v1/auth/login` | عام (بريد + كلمة مرور) |
| POST | `/api/v1/auth/refresh` | عام (يتطلب refresh token صالح) |
| POST | `/api/v1/auth/logout` | عام (idempotent) |
| POST | `/api/v1/auth/change-password` | أي حساب مسجّل دخول (لنفسه فقط، يتطلب كلمة المرور الحالية) |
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
| GET, POST, PUT, DELETE | `/api/v1/clinics/{id}/costs[/​{id}]` | صلاحية `cost` |
| GET, POST, PUT, DELETE | `/api/v1/clinics/{id}/expenses[/​{id}]` | صلاحية `cost` |
| GET, POST | `/api/v1/clinics/{id}/queue` | صلاحية `queue` |
| PUT | `/api/v1/clinics/{id}/queue/{id}/called` | نفس ما سبق |
| DELETE | `/api/v1/clinics/{id}/queue/{id}` | نفس ما سبق |
| GET, POST, PUT, DELETE | `/api/v1/clinics/{id}/lab-tests[/​{id}]` | صلاحية `laboratory` |
| GET, POST, PUT, DELETE | `/api/v1/clinics/{id}/lab-groups[/​{id}]` | نفس ما سبق |
| GET, POST, PUT, DELETE | `/api/v1/clinics/{id}/lab-requests[/​{id}]` | نفس ما سبق |
| GET, POST, PUT, DELETE | `/api/v1/clinics/{id}/xray-types[/​{id}]` | صلاحية `x_ray` |
| GET, POST, PUT, DELETE | `/api/v1/clinics/{id}/xray-requests[/​{id}]` | نفس ما سبق |
| GET, POST, PUT, DELETE | `/api/v1/clinics/{id}/pharmacy-drugs[/​{id}]` | صلاحية `pharmacy` |
| GET, POST, DELETE | `/api/v1/clinics/{id}/pharmacy-transactions[/​{id}]` | نفس ما سبق |
| GET, POST, PUT, DELETE | `/api/v1/clinics/{id}/medical-conditions[/​{id}]` | صلاحية `medical_conditions` |
| GET, POST, PUT, DELETE | `/api/v1/clinics/{id}/oral-conditions[/​{id}]` | نفس ما سبق (لا صلاحية منفصلة للفم في التطبيق) |
| GET, POST, PUT, DELETE | `/api/v1/clinics/{id}/notes[/​{id}]` | صلاحية `notes` |
| GET, POST, PUT, DELETE | `/api/v1/clinics/{id}/todos[/​{id}]` | صلاحية `dashboard_todo` |
| GET, POST | `/api/v1/clinics/{id}/messages` | صلاحية `messages` — رسائل بين الموظفين (broadcast لكل العيادة أو رسالة مباشرة) |
| PUT | `/api/v1/clinics/{id}/messages/{id}/read` | نفس ما سبق، ولمُستلِم الرسالة المباشرة فقط |
| GET | `/api/v1/clinics/{id}/staff-directory` | صلاحية `messages` — أسماء الموظفين لاختيار مُستلِم |
| WS | `/api/v1/clinics/{id}/realtime` | نفس مصادقة REST (Bearer JWT كـ header عند فتح الاتصال) — يدفع الرسائل الجديدة فور وصولها لكل جهاز متصل حاليًا، بديل محلي (LAN) لأي push يعتمد إنترنت حقيقي كـ FCM لأن هذا السيرفر يعمل على شبكة Wi-Fi محلية بلا ضمان اتصال إنترنت |

## التحقق الذي تم فعليًا

- `gradle clean build` من جذر `clinic-system/` — **ناجح**، **137 اختبارًا** عبر
  كل الموديولات (unit + migration + repository tests على SQLite حقيقي +
  API integration عبر `testApplication` + rate-limit + عزل بين العيادات +
  صلاحيات super-admin)، **صفر إخفاقات**. (كان 49 اختبارًا عند نهاية Phase 3؛ ارتفع
  مع كل موديول Domain أُضيف لاحقًا — راجع تحديثات هذا الملف أدناه لتفاصيل كل واحد.)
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

## تحديث: خمسة موديولات جديدة — `:finance`، `:queue`، `:laboratory`، `:xray`، `:pharmacy`

استمرار لنفس نمط `:patients`/`:prescriptions` (أعمدة مكتوبة النوع للحقول البسيطة
+ حقل/حقول JSON مبهمة للبيانات المتداخلة/القوائم)، دومين تلو الآخر، كل واحد بموديول
Gradle مستقل واختباراته الخاصة:

- **`:finance`** — `CostEntry` (دخل مرتبط بمريض) و`ExpenseEntry` (مصاريف العيادة)،
  كلاهما تحت صلاحية `cost` الواحدة (تطابق كيف يجمّعهما تطبيق Flutter فعليًا).
- **`:queue`** — تذاكر الانتظار (إنشاء/عرض/تحديد كمُنادى/حذف). منطق الصوت/TTS
  والبث عبر الشبكة المحلية في `queue_provider.dart` بقي كما هو تمامًا — غير مرتبط
  بـ Firestore أصلًا.
- **`:laboratory`** — `LabTest` (كتالوج الفحوصات) + `LabGroup` (باقات/عروض) +
  `LabRequest` (طلب فحص لمريض، بمسار حالة pending→completed ونتائج).
- **`:xray`** — نفس نمط المختبر بالضبط: `XRayType` (كتالوج) + `XRayRequest`، لكن
  بدون "مجموعات" (لا مفهوم مكافئ لها في الأشعة أصلًا).
- **`:pharmacy`** — `PharmacyDrug` (كتالوج/مخزون) + `PharmacyTransaction` (بيع/شراء).
  **قرار نطاق واعٍ**: الموردون (`pharmacy_suppliers`) وقوائم الفئات/الأدراج
  (`pharmacy_categories`/`pharmacy_drug_categories`/`pharmacy_boxes`) **بقيت على
  Firestore عمدًا** في هذا التمرير — بيانات مرجعية بسيطة (قوائم أسماء) وليست سجلات
  سريرية/مالية جوهرية، ودمجها الآن كان سيضخّم الدفعة بدل تركيز الجهد على الأساسيات
  الفعلية (الدواء والمعاملة). عند الحاجة تُضاف كموديول صغير لاحق بنفس النمط.
  تعديل تبعي واحد: `_initPrescriptionCloudListener` في `pharmacy_provider.dart` كان
  يقرأ `prescription_history` مباشرة من Firestore — بعد ترحيل الوصفات لـ
  clinic-system، هذا كان سيصبح مصدرًا فارغًا/قديمًا بصمت، فاستُبدل بجلب من
  `/prescriptions` هنا بدل تجاهل الخطأ.

عميل Flutter مربوط بكل هذا الآن (`cost_provider.dart`، `expense_provider.dart`،
`queue_provider.dart`، `laboratory_provider.dart`، `xray_provider.dart`،
`pharmacy_provider.dart`) بنفس أسلوب `PatientProvider`. **116 اختبارًا، صفر إخفاقات**
عبر `gradle clean build` الكامل (تحقّق فعلي، وليس افتراضًا).

## تحديث: `:conditions` و`:notes` — الحالات المرضية/الفموية، الملاحظات، والمهام

استمرار لنفس النمط، لكن هذه الدومينات الأربعة أبسط بكثير من دفعة المختبر/الأشعة/الصيدلية
(نماذج مسطّحة بدون بيانات متداخلة تُذكر):

- **`:conditions`** — `MedicalCondition` و`OralCondition`، كلاهما كتالوج مرجعي بسيط
  (اسم + فئة + صورة اختيارية + علم "مقفل"). لا صلاحية منفصلة للحالات الفموية في
  `permission_constants.dart`، فتتشارك مع الحالات المرضية صلاحية `medical_conditions`
  الواحدة — تحقّقت من هذا بالبحث الفعلي بالكود، لم أخمّنه.
- **`:notes`** — `Note` (ملاحظة نصية حرة) و`TodoItem` (بند بقائمة مهام لوحة التحكم،
  صلاحية `dashboard_todo` تحديدًا؛ مجموعة `inventory_todo` المنفصلة في التطبيق لا
  يوجد لها نموذج بيانات فعلي بعد فلم تُربط بأي شيء).

عميل Flutter مربوط بكل هذا الآن (`medical_condition_provider.dart`،
`oral_condition_provider.dart`، `note_provider.dart`، `todo_provider.dart`).
**137 اختبارًا، صفر إخفاقات** عبر `gradle clean build` كامل.

## تحديث: `:cosmetic` — الجلسات متعددة الأنواع، الباقات، الكتالوج، والإعدادات

كان هذا الدومين مؤجَّلًا عمدًا (انظر الإصدار السابق من هذا القسم) بسبب تعقيده
البنيوي الحقيقي: `CosmeticSession` في تطبيق Flutter هو صنف مجرّد له 4 أصناف فرعية
(`LaserSession`, `BotoxSession`, `FillerSession`, `SkinCareSession`) بحقول مختلفة
تمامًا حسب النوع. القرار المعماري هنا هو تمديد نفس فلسفة "أعمدة مكتوبة + عمود JSON
معتم واحد" (المستخدمة أصلًا في `Patient.clinicalDataJson`) إلى حالتها الأكثر
طبيعية — تعدد الأشكال الحقيقي:

- **`CosmeticSession`** — أعمدة مكتوبة للحقول المشتركة عبر كل الأنواع
  (`patientId`, `patientName`, `date`, `priceIQD/USD`, `paidIQD/USD`, `doctorId`,
  `notes`, `type`)، وعمود واحد معتم `detailsJson` لكل ما يخص النوع تحديدًا (جهاز/تردد
  الليزر، علامة/مناطق البوتوكس، حجم/دفعة الفيلر، نوع علاج/كوكتيل العناية بالبشرة)،
  إضافة لقائمة `visits` وصور قبل/بعد — لا يستعلم عنها السيرفر أبدًا فرديًا. لا حذف
  للجلسات (يطابق أن `cosmetic_provider.dart` لا يملك أي دالة حذف للجلسات).
- **`CosmeticPackage`** — باقة جلسات مدفوعة مسبقًا؛ بلا حذف أيضًا (يُخصم منها فقط عبر
  تحديث `usedSessions`، مطابقةً لمنطق `_deductFromPackage` في العميل).
- **`CosmeticCatalogService`** — عرض سعر/تكلفة/نسبة طبيب، له CRUD كامل (يطابق
  `addCatalogService`/`updateCatalogService`/`deleteCatalogService` في العميل).
- **`CosmeticSettings`** — صف واحد فقط لكل عيادة (`clinicId` نفسه هو المفتاح الأساسي،
  وليس `id` مولّدًا)، بعمود `exchangeRate` مكتوب وعمود `detailsJson` معتم يحمل إعدادات
  أجهزة الليزر وقوائم علامات البوتوكس/الفيلر وعلاجات/أمصال العناية بالبشرة، إضافة إلى
  `patientLaserDefaults` (إعدادات ليزر افتراضية لكل مريض) — بيانات مساعدة على مستوى
  العيادة لا تستحق جدولًا منفصلًا.

نقاط الـ API: `/api/v1/clinics/{clinicId}/cosmetic-sessions` (GET/POST/PUT، بلا
DELETE)، `/cosmetic-packages` (GET/POST/PUT، بلا DELETE)، `/cosmetic-catalog`
(CRUD كامل)، و`/cosmetic-settings` (GET يُعيد 204 عند عدم وجود إعدادات محفوظة بعد،
وPUT كـ upsert) — كلها خلف صلاحية `cosmetic` الموجودة فعليًا في
`permission_constants.dart` (تحقّقت بالبحث الفعلي، لم أخمّنها).

عميل Flutter مربوط بالكامل الآن (`cosmetic_provider.dart` بلا أي استدعاء Firebase/
Firestore متبقٍ)، مع الحفاظ على النسخ الاحتياطي المحلي (`cosmetic_backup.json`) وكل
منطق الأعمال الصرف (عمولات الأطباء، استهلاك الفيلر، أهلية إعادة اللمسة المجانية
للبوتوكس، صلاحية الغرفة) دون تغيير.

**23 اختبارًا جديدًا (18 وحدة + 5 تكامل عبر HTTP)، صفر إخفاقات** — تحقّق فعلي عبر
`gradle build` كامل لكل الموديولات، وليس ادّعاءً.

## تحديث: الموردون وقوائم الفئات/الأدراج للصيدلية

كانت هذه مؤجَّلة عمدًا في تحديث الصيدلية الأول (أعلاه) بوصفها "بيانات مرجعية بسيطة".
أُضيفت الآن كامتداد لموديول `:pharmacy` الموجود بدل موديول جديد، بثلاثة كيانات:

- **`PharmacySupplier`** — كيان عادي بمعرّف `id` مولَّد، CRUD كامل، يطابق نموذج
  `PharmacySupplier` في Flutter تمامًا (اسم + رقم تواصل + بريد + عنوان + ملاحظات).
- **`PharmacyCategory`** — يوحّد قائمتي العميل المنفصلتين محليًا (`formCategories` و
  `drugCategories`) في جدول واحد مميَّز بعمود `type` ('form'|'drug') — بالضبط نفس
  الشكل الذي يستخدمه كاش SQLite المحلي للعميل نفسه أصلًا. **`name` هو المفتاح
  الطبيعي وليس `id` مولَّدًا**: الدواء يشير إلى فئته بالاسم لا بمعرّف، تمامًا كما كان
  معرّف المستند في Firestore هو الاسم نفسه سابقًا.
- **`PharmacyBox`** — نفس منطق `PharmacyCategory` (اسم كمفتاح طبيعي)، لموقع
  التخزين (`PharmacyDrug.box`).

**قرار معماري متعمّد**: خلافًا للتصميم الأصلي في Firestore (حيث كانت قوائم الفئات
عامة/غير مرتبطة بعيادة تحديدًا، بينما الأدراج والموردون كانا مرتبطين)، على هذا
السيرفر **الثلاثة جميعًا مقيّدة بـ `clinicId`** — نفس عزل البيانات المطبَّق في كل
دومين آخر بلا استثناء. إبقاء قوائم الفئات عامة بين كل العيادات كان سيكشف بيانات
عيادة لعيادة أخرى، وهذا تناقض مع تصميم النظام متعدد العيادات بأكمله، لا قرارًا
مقصودًا في التصميم الأصلي.

نقاط الـ API: `/api/v1/clinics/{clinicId}/pharmacy-suppliers` (CRUD كامل بمعرّف)،
`/pharmacy-categories?type=form|drug` (GET/POST بالاسم، PUT/DELETE على
`/{name}?type=...` لإعادة التسمية/الحذف)، `/pharmacy-boxes` (نفس الشكل بلا `type`)
— كلها خلف صلاحية `pharmacy` نفسها.

عميل Flutter مربوط بالكامل (`pharmacy_provider.dart`) — لا استدعاء Firebase/Firestore
متبقٍ في الملف كله الآن (كان هذا آخر جزء منه يعتمد عليها). **21 اختبارًا جديدًا
(18 وحدة + 3 تكامل عبر HTTP إضافية على `PharmacyRouteTest` الموجود)، صفر إخفاقات**
— تحقّق فعلي عبر `gradle build` كامل، وليس ادّعاءً.

## تحديث: `role_templates` — قوالب صلاحيات الأدوار لكل عيادة

جدول `role_templates` جديد، أُضيف لموديول `:identity` الموجود (وليس موديولًا مستقلًا، لأنه
مفهوم هوية/صلاحيات مباشر) — يجعل "أي واجهات تظهر لكل دور" بيانات قابلة للمزامنة عبر
الأجهزة بدل مجرد `SharedPreferences` محلية كما كانت.

**القرار المعماري**: القوالب الافتراضية الكاملة (كل صلاحية تحصل عليها "طبيب" أو "استقبال"
جديد افتراضيًا) تبقى معرَّفة مرة واحدة فقط، في طرف Flutter
(`PermissionProvider._loadRoleTemplates`) — تكرارها على السيرفر كان سيعني نسختين
لقائمة ضخمة تتغيّر باستمرار، لبيانات لا يفسّرها السيرفر أصلًا. **السيرفر يخزّن فقط
تخصيصات كل عيادة**: دور بلا صف = لم يُخصَّص بعد، فيرجع العميل لقالبه الافتراضي المدمج —
بالضبط نفس نمط "صف واحد لكل عيادة، غيابه يعني عدم التخصيص" المستخدم في
`CosmeticSettings`/`PharmacySettings` سابقًا.

- **`GET /api/v1/roles`** — قائمة الأدوار التسعة الثابتة (`UserRole` enum) — "جدول الأدوار"
  المطلوب صراحة، مصدر حقيقة واحد بدل تكرار enum يدويًا في كل طرف.
- **`GET /api/v1/clinics/{clinicId}/role-templates`** — قائمة التخصيصات المحفوظة لهذه
  العيادة فقط (الأدوار غير المخصَّصة ببساطة غائبة عن القائمة).
- **`PUT /api/v1/clinics/{clinicId}/role-templates/{role}`** — حفظ/استبدال صلاحيات دور
  محدد (upsert).
- كلها خلف صلاحية `system_users` نفسها التي تحمي إدارة المستخدمين أصلًا.

**إدارة المستخدمين ربطت بالكامل بـ`clinic-system` الآن أيضًا** (كانت متروكة على
Firestore بالكامل رغم وجود مسارات `/users` جاهزة من قبل): `PermissionProvider` في
Flutter لم يعد يستدعي Firestore إطلاقًا لإضافة/تعديل/حذف/سرد المستخدمين أو قوالب
الأدوار. **قرار مهم**: `clinic-system` لا يدعم حذفًا فعليًا للمستخدمين (معرّفهم قد
يكون مرجَّعًا من مرضى/وصفات/سجلات أخرى) — زر "حذف" في الواجهة أصبح يُعطِّل الحساب
(`isActive: false`) بدل حذفه، ويُخفى محليًا فورًا. أُزيل أيضًا مسار التسجيل التلقائي في
Firebase Auth عند إنشاء مستخدم جديد (`system_users_screen.dart`) لأنه كان سيتعارض مع
معرّف المستخدم الحقيقي الذي يولّده `clinic-system` الآن.

**قيد معروف**: `clinic-system` لا يُعيد كلمة المرور بنص صريح أبدًا (يخزّن Hash فقط)، فمزامنة
مستخدم من جهاز آخر لا تُحضر معه كلمة مرور صالحة لتسجيل دخول محلي/دون اتصال على هذا
الجهاز حتى يسجّل دخوله مرة واحدة بنفسه — نفس أسلوب توثيق الفجوات المعروفة المتّبع في
بقية هذا المشروع، وليس تجاهلًا للمشكلة.

**15 اختبارًا جديدًا (5 وحدة على `:identity` + 5 تكامل عبر HTTP على `:api`)، صفر
إخفاقات** — تحقّق فعلي عبر `gradle build` كامل.

## تحديث: رفع صور وأشعة المريض (أول قدرة رفع ملفات حقيقية في المشروع)

قبل هذا التحديث، `imagePaths`/`radiographPaths` في نموذج المريض كانت مسارات ملفات
**محلية على الجهاز فقط** — تُزامَن كنصوص ضمن `clinicalDataJson`، لكن الصورة نفسها لا
تُزامَن أبدًا، فتظهر مكسورة/مفقودة على أي جهاز آخر غير الذي التقطها. لا Firebase
Storage كان مستخدَمًا أصلًا (تحقّقت بالبحث الفعلي في الكود قبل البناء)، فلا شيء
لاستبداله — كانت فجوة حقيقية، وليست ميزة قائمة تُنقَل من مكان لمكان.

**القرار المعماري (بموافقة المستخدم)**: تخزين الملفات كقرص محلي بجانب قاعدة بيانات
السيرفر نفسه (`AppConfig.uploadsPath`, افتراضيًا `./data/uploads`) — بلا تعقيد
تخزين كائنات خارجي، يناسب فلسفة "سيرفر عيادة واحدة" في هذا المشروع، ويستفيد من نفس
فحص مساحة القرص (`StorageHealth`) الموجود أصلًا. **النطاق الأول**: صور وأشعة
المريض (الأهم عمليًا)، ثم صورة الملف الشخصي للمستخدم بنفس البنية (انظر أدناه)؛
صور قبل/بعد التجميل وصورة دواء الصيدلية لا تزال محلية فقط (انظر "القادم" أدناه).

- **`PatientFile`** — كيان جديد في موديول `:patients` الموجود (وليس موديولًا
  مستقلًا): `id`, `clinicId`, `patientId`, `kind` ('photo'|'radiograph'),
  `originalFileName`, `contentType`, `sizeBytes`, `storagePath` (نسبي لمجلد الرفع،
  وليس مطلقًا، حتى ينتقل السيرفر لمسار آخر دون كسر الصفوف القديمة), `createdAt`.
  `PatientFileStorage` يفصل منطق كتابة/قراءة/حذف البايتات على القرص عن طبقة قاعدة
  البيانات، تمامًا مثل الفصل المعتاد بين Repository وTable في كل دومين آخر هنا.
- **حد حجم منفصل للرفع**: `MAX_REQUEST_BODY_BYTES` (الافتراضي 1 MiB) صغير جدًا لصورة
  حقيقية، فأضفت `MAX_UPLOAD_BYTES` (افتراضيًا 64 MiB — كان 15 MiB، وهو صغير على ملفات STL لمسح الفم) يُطبَّق فقط على طلبات
  `multipart/form-data` تحديدًا — كل طلب JSON آخر يبقى محدودًا بالحد الصغير كما كان.

نقاط الـ API: `POST /api/v1/clinics/{clinicId}/patients/{patientId}/files?kind=photo|radiograph`
(رفع multipart)، `GET` لنفس المسار (قائمة ملفات المريض)، و`GET`/`DELETE
/api/v1/clinics/{clinicId}/files/{fileId}` (تنزيل/حذف البايتات الفعلية) — كلها خلف
صلاحية `patients` نفسها (الصور جزء من سجل المريض، لا صلاحية منفصلة لها).

عميل Flutter مربوط بالكامل: `PatientProvider` يحفظ محليًا أولًا (نفس السلوك القديم،
لعرض فوري)، ثم يرفع للسيرفر في الخلفية ويستبدل المسار المحلي بمرجع السيرفر عند
النجاح — فشل الرفع (بلا اتصال، إلخ) يُبقي النسخة المحلية بلا كسر. `patient_details_screen.dart`
و`image_comparison_screen.dart` يعرضان الصورة عبر `Image.network` (مع ترويسة
Authorization) أو `Image.file` حسب كون المسار مرجع سيرفر أو مسارًا محليًا.

**8 اختبارات جديدة (5 وحدة على `:patients` + 3 تكامل HTTP كاملة على `:api` تشمل
رفع/سرد/تنزيل/حذف فعليًا عبر multipart حقيقي)، صفر إخفاقات** — تحقّق فعلي عبر
`gradle build` كامل، وليس ادّعاءً.

### صورة الملف الشخصي للمستخدم (استبدال Google Drive)

كانت `ClinicUser.profileImage` تُحدَّث محليًا فقط عبر رفع لـ Google Drive
(`GoogleDriveService.uploadFile` في Flutter) — أُضيفت الآن نفس بنية "قرص محلي على
السيرفر" أعلاه لصورة المستخدم أيضًا:

- عمود جديد `profile_image_content_type` على `clinic_users` (migration `V17`)؛
  `profileImage` نفسه يخزّن الآن مسار التخزين (`profile-images/{clinicId}/{userId}`
  عبر `UserProfileImageStorage` — مسار حتمي واحد لكل مستخدم، إعادة الرفع تستبدل
  الملف القديم مباشرة، بلا صفوف متعددة كما في ملفات المريض) بدل معرّف Google Drive.
- **صلاحية مختلفة عن كل مسار آخر تقريبًا**: لا يوجد كود صلاحية واحد يحرس هذا
  المسار (`requirePermission` لا يناسب "كل مستخدم نشط يدير صورته هو")؛ بدلًا من
  ذلك `PUT`/`DELETE /api/v1/clinics/{clinicId}/users/{id}/profile-image` تسمحان
  بالتعديل للمستخدم نفسه أو لأي حامل صلاحية `system_users` فقط، بينما `GET` تسمح
  لأي عضو نشط في نفس العيادة (الصورة أصلًا ظاهرة في `system_users_screen.dart`
  لكل الزملاء) — منطق التفويض مكتوب يدويًا في `UserProfileImageRoutes.kt` فوق
  دوال `authenticate`/`requireClinicAccess` القابلة لإعادة التركيب، لا فوق
  `requirePermission` ذات كود الصلاحية الواحد.
- عميل Flutter: `ClinicSystemApiService.uploadUserProfileImage`/`deleteUserProfileImage`،
  و`PermissionProvider.updateProfileImage` تحوّلت من "محلي فقط" إلى رفع فعلي
  للسيرفر (ترجع `bool` نجاح بدل `void`). `profile_screen.dart`،
  `login_screen.dart` (قائمة الدخول السريع)، و`settings_screen.dart` تعرض الصورة
  الآن عبر `Image.network` + ترويسة Authorization بدل رابط Google Drive المباشر.

**3 اختبارات جديدة (وحدة على `UserProfileImageService` + تكامل HTTP على المسارات
الثلاثة تشمل رفع الذات، رفع الأدمن لغيره، ورفض الزميل غير الأدمن)، صفر إخفاقات** —
تحقّق فعلي عبر `gradle build` كامل.

### صورة دواء الصيدلية وصور قبل/بعد جلسات التجميل

آخر فجوتين مذكورتين أدناه سابقًا في "القادم" — أُغلقتا بنفس بنية "قرص محلي على
السيرفر" أعلاه، بلا أي جديد معماري:

- **صورة دواء الصيدلية**: `PharmacyDrugsTable.imagePath` كان عمودًا نصيًا عاديًا لا
  رفع حقيقي وراءه (القيمة تُقبل وتُخزَّن كنص فقط). أضفنا `PharmacyDrugImageService`/
  `PharmacyDrugImageStorage` (مسار حتمي واحد لكل دواء، بالضبط كصورة البروفايل
  أعلاه) + عمود `image_content_type` جديد (migration `V18`). `imagePath` لم يعد
  قابلًا للكتابة من طلب الإنشاء/التعديل — يُضبط فقط عبر
  `PUT`/`GET`/`DELETE /api/v1/clinics/{clinicId}/pharmacy-drugs/{id}/image`،
  ويُرجَع كرابط قابل للتنزيل في الاستجابة (نفس تحويل `ClinicUserRoutes.toResponse`).
- **صور قبل/بعد التجميل**: `beforeImagePaths`/`afterImagePaths` (على الجلسة
  والزيارة معًا) كانت تُزامَن كنصوص فقط ضمن `detailsJson` المبهم — الصورة نفسها لا
  تُرفع أبدًا. أضفنا `CosmeticSessionFile`/`CosmeticSessionFileService`/`Storage`
  (جدول مستقل جديد `cosmetic_session_files`، migration `V19`) بنفس بنية
  `PatientFile` تمامًا (`kind`: `"before"`|`"after"`)، مفهرَسة بمعرّف **الجلسة** لا
  الزيارة (الزيارة المتداخلة في `detailsJson` لا معرّف سيرفر مستقل لها). نقاط الـ
  API: `POST`/`GET /api/v1/clinics/{clinicId}/cosmetic-sessions/{sessionId}/files`
  و`GET`/`DELETE /api/v1/clinics/{clinicId}/cosmetic-files/{fileId}`.

عميل Flutter مربوط بالكامل: `PharmacyProvider.uploadDrugImage`/`deleteDrugImage`
(`pharmacy_screen.dart` يرفع فور حفظ الدواء)، و`CosmeticProvider.uploadSessionImage`
(`cosmetic_session_sheet.dart`/`cosmetic_visit_sheet.dart` يرفعان كل صورة محلية
جديدة قبل حفظ الجلسة/الزيارة، مع الإبقاء على المسار المحلي إذا فشل الرفع) — كل نقاط
عرض هذه الصور (البطاقة، شاشة المقارنة، شيتات الجلسة/الزيارة، `pharmacy_screen.dart`)
تفرّق الآن بين مرجع سيرفر (`Image.network` + ترويسة Authorization) ومسار محلي
(`Image.file`)، بنفس نمط صور المريض.

**15 اختبارًا جديدًا (وحدة + تكامل HTTP على كلا المسارين)، صفر إخفاقات** — تحقّق فعلي
عبر `gradle build` كامل، وعبر `flutter build linux --debug` حقيقي على جانب العميل
(وليس `flutter analyze` فقط — التجربة السابقة أثبتت أن التحليل الساكن يفوّت أخطاء
تجميع حقيقية).

## تحديث: واجهة الويب — السيرفر يقدّم نسخة المتصفح من التطبيق

أي جهاز على شبكة العيادة يفتح النظام من المتصفح على عنوان السيرفر نفسه
(`http://<عنوان-السيرفر>:8080/`) بدون تثبيت أي تطبيق. الصفحة هي نفس `clinic-app` مبنيًا للويب،
وتتصل تلقائيًا بالسيرفر الذي فُتحت منه (لا حاجة لإدخال عنوان السيرفر).

- **المسار**: `api/.../routes/WebUiRoutes.kt` يُسجَّل آخر شيء وكـ catch-all، فكل مسارات
  `/api` و`/health` تبقى كما هي، وأي مسار تحت `/api` غير موجود يبقى 404 بصيغة JSON.
- **مصدر الملفات**: `WEB_UI_PATH` إن عُيّن، وإلا مجلد `webui/` على الـ classpath (يُضمَّن في
  jar السيرفر، ومنه في APK الخاص بـ clinic-host وفي desktop-host دون أي خطوة إضافية)، وإلا لا شيء
  ويعمل السيرفر API فقط كما كان.
- **التجهيز**: `clinic-app/tool/build_web_ui.ps1` (ويندوز) أو `build_web_ui.sh` يبني نسخة الويب
  بـ `--no-web-resources-cdn` (لتعمل بدون إنترنت) وينسخها إلى `api/src/main/resources/webui/`
  (مُستثنى من git). شغّله قبل بناء السيرفر أو الـ APK.
- **التخزين المؤقت**: أسماء ملفات Flutter ثابتة (`main.dart.js`)، لذا كل ملف يُرسل بـ
  `Cache-Control: no-cache` مع ETag؛ المتصفح يتحقق في كل فتح ويأخذ 304 حتى يتغير البناء.

حدود معروفة في نسخة المتصفح: الطابعة الحرارية (بلوتوث/USB)، نموذج الذكاء الاصطناعي على الجهاز،
كاميرا ANESOK، وقاعدة SQLite المحلية غير متاحة في المتصفح؛ ورفع الملفات/الصور من المتصفح لا يزال
يستخدم مسارات ملفات الجهاز ويحتاج تكييفًا لاحقًا.

## تحديث: ترخيص السيرفر، الفترة التجريبية، والإيقاف عن بُعد

- **الفترة التجريبية:** 14 يوماً من أول تشغيل لهذا الإصدار، بكل الميزات. تاريخ بدايتها محفوظ في قاعدة البيانات (جدول `license_meta`) وفي ملف `<اسم القاعدة>-license.json` بجانبها، فحذف أحدهما لا يعيدها، وإرجاع ساعة الجهاز لا يطيلها.
- **بعد انتهائها بلا تفعيل:** عرض فقط. كل طلب تعديل على `/api/v1` يُرفض بـ 403 ورمز `LICENSE_REQUIRED`، والقراءة والطباعة تعمل. لا تُحذف أي بيانات.
- **التفعيل:** برمز من بوابة التراخيص على الاستضافة (المنتج `clinichost`، نفس البوابة التي ترخّص نسخ نظام العيادات الأخرى). السيرفر يرسل الرمز ورقم الجهاز إلى `POST /api/v1/offline/activate`، والبوابة تربط الرمز بالجهاز وتعيد ترخيصاً موقّعاً (Ed25519) يتحقق منه السيرفر ويحفظه.
- **الإيقاف والتشغيل عن بُعد:** بعد التفعيل يسأل السيرفر البوابة (`GET /api/v1/offline/latest`) كل 3 ساعات. إيقاف الرمز أو تحريره من الجهاز في البوابة يجعلها ترد 403، فيتوقف السيرفر عن خدمة التطبيقات (رمز `SERVER_STOPPED`) عدا تسجيل الدخول وحالة الترخيص، ويسأل كل 10 دقائق حتى يُعاد تشغيله هناك. انقطاع الإنترنت لا يوقف السيرفر.
- **الواجهات:** `GET /api/v1/license` (مفتوح)، `POST /api/v1/license/activate` و`/check` (لمدير النظام)، وبطاقة «ترخيص السيرفر» في صفحة `/server-admin`، وشاشة «ترخيص السيرفر» في إعدادات التطبيق مع شريط تنبيه أعلى الشاشات.
- `CLINIC_LICENSE_SERVER` يغيّر عنوان البوابة (https فقط) للتجربة على استضافة أخرى.

## القادم (لم يُبنَ بعد، بانتظار قرار)

- طباعة/تذاكر — لم تُبنَ.
- Audit logging (مثل `server/`) للتعديلات على كل هذه السجلات — لم يُبنَ في
  هذا التمرير عمدًا، لكنه إضافة طبيعية تالية.
- تقرير PDF المطبوع (`patient_report_screen.dart`) لا يزال يقرأ الصور كملف محلي
  فقط (`File(path).existsSync()`) — صورة رُفعت من جهاز آخر ولا نسخة محلية لها على
  هذا الجهاز ببساطة لا تظهر في التقرير المطبوع (مربع فارغ بصمت، لا خطأ)؛ يحتاج
  جلب البايتات عبر HTTP قبل التضمين، لم يُبنَ ضمن هذا النطاق.
- التحقق الفعلي من `clinic-host/` على جهاز أندرويد حقيقي (خصوصًا سائق SQLDroid) —
  لم يتوفر SDK/محاكي أندرويد في البيئة التي كتبت هذا المشروع.
