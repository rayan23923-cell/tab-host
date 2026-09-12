# Integration with clinic-system (replaces Firebase for most clinical/financial domains)

This copy of the app (originally `mikrotik_manager`, Dart package `azo_clinic`) has been
wired to the Kotlin/Ktor backend in `../clinic-system/` for **login**, **patients**,
**prescriptions**, **costs/expenses**, **queue**, **laboratory**, **x-ray**,
**pharmacy (drugs + transactions + suppliers + category/box lists)**,
**medical/oral conditions**, **notes**, **to-dos**,
**cosmetic (sessions + packages + catalog + settings)**,
**staff accounts + role templates**, and **patient photo/radiograph uploads** — replacing
Firebase Auth + Firestore for those flows. `pharmacy_provider.dart` no longer makes any
Firebase/Firestore call at all.

Still on Firestore, deliberately: printing/tickets — not started.

**Mikrotik/router integration removed entirely** — the router connection (`RouterProvider`,
`MikrotikService`, `router_os_client`/`ftpconnect`/`udp` packages), hotspot user management
(`HotspotUsersScreen`), the router's own file manager and interface list screens, LAN device
discovery (`MikrotikDiscoveryService`), router-based backup/sync (`BackupProvider`'s router
branch, `PatientProvider.syncPatientToMikrotik`/`syncAllData`/`fetchPatientsFromMikrotik`,
`PermissionProvider.syncWithRemote`, `CostProvider`/`DrugCatalogProvider.syncToRouter`), and the
printer's router-triggered beep were all deleted — this was leftover infrastructure from the
`mikrotik_manager` prototype, fully superseded by `clinic-system` for staff/patient data and by
Google Drive/local storage for backups. Non-functional leftover naming (the Firebase project id
`mikrotik-manager-sync`, native `MethodChannel` names, the `admin@mikrotik.clinic` default email)
was deliberately left alone since changing it risks breaking the real Firebase project or the
Dart↔native Android bridge.

**Not a Firebase migration**: patient photos/radiographs never went through Firebase Storage —
that dependency was already absent from this app (confirmed by grep before building anything).
The real gap was that `imagePaths`/`radiographPaths` were saved to local device storage only,
so a photo captured on one tablet was simply missing/broken on every other device — this pass
adds the missing upload capability from scratch, it doesn't replace anything.

See `clinic-system/README.md` for the full remaining-domains list and the plan published
as an artifact earlier in this session.

## What changed

- **`lib/config/api_config.dart`** (new) — the clinic-system server's base URL, persisted via
  `shared_preferences`. Defaults to `http://localhost:8080`. **Set this to the LAN address of
  the machine running `clinic-system`'s `:api` module** before this app is used for real
  (`ApiConfig.setBaseUrl('http://192.168.x.x:8080')`) — there's no discovery for it yet. Wire a
  settings-screen field to it when one is wanted; none exists yet.
- **`lib/services/clinic_system_api_service.dart`** (new) — the HTTP client for clinic-system:
  login/refresh/logout, and patient CRUD. Splits a full `Patient.toJson()` map into the
  server's typed fields plus one opaque `clinicalData` JSON object (dental chart, tooth
  surfaces, radiograph tags, anamnesis, treatment plans, ratings, follow-ups, image/drive
  references — see `kPatientClinicalDataKeys`), and flattens a `PatientResponse` back into the
  shape `Patient.fromJson` expects.
- **`lib/services/auth_service.dart`** — added `apiLogin(email, password)`, which calls
  clinic-system and builds a `ClinicUser` straight from its response. The existing Firebase
  methods (`signIn`, `signUp`, `sendPasswordResetEmail`, `cloudLogin`, ...) are untouched.
- **`lib/screens/login_screen.dart`** — both login paths (the main "Connect" button and the
  saved-account quick-login dialog) now call `apiLogin` instead of Firebase's `cloudLogin` +
  `FirestoreService().getUserProfile`. **Login is now by email**, not username — the app's own
  local/offline fallback (comparing a locally cached `ClinicUser`) is unchanged.
- **`lib/providers/patient_provider.dart`** — every `_firebaseSync.syncData('patients', ...)`
  call now goes through a single new `_syncPatientToApi` helper instead (create-then-update for
  new patients, plain update for every mutation — ratings, follow-ups, treatment plans, dental
  chart, images, radiographs, etc. all funnel through the same call). Fetching now calls
  `GET /clinics/{id}/patients` directly rather than Firestore's paginated query.
- **`lib/main.dart`** — loads the saved API base URL at startup (`ApiConfig.load()`).
- **`lib/services/clinic_system_api_service.dart`** also gained `listPrescriptions`,
  `createPrescription`, `getPrescription`, `updatePrescriptionStatus`, and
  `deletePrescription`. `drugs` (the client's `Drug` list) is sent through as one opaque JSON
  array, same reasoning as `clinicalData` for patients.
- **`lib/providers/prescription_history_provider.dart`** — every `_firebaseSync` call replaced
  with the matching `ClinicSystemApiService` call: `addPrescription` now POSTs a create,
  `updatePrescriptionStatus` PUTs the status endpoint, `clearHistory` DELETEs each record, and
  `getPrescriptionById`'s cloud fallback now GETs from clinic-system instead of querying
  Firestore directly. The local `SharedPreferences` cache and the LAN `RemoteSyncService`
  broadcast (used for e.g. pushing a fresh prescription to a printer/receiver device on the
  same network) are unrelated to Firebase and were left untouched.
- **`lib/providers/cost_provider.dart`** and **`lib/providers/expense_provider.dart`** — same
  treatment as patients/prescriptions.
- **`lib/providers/queue_provider.dart`** — only its Firestore CRUD calls were replaced; the LAN
  audio/TTS broadcast and remote-receiver mode (`RemoteSyncService`) are a separate, unrelated
  peer-to-peer feature and were left untouched.
- **`lib/providers/laboratory_provider.dart`** and **`lib/providers/xray_provider.dart`** — both
  cover a catalog (`lab_tests`/`lab_groups` or `xray_types`) plus a request/order list, now
  synced through clinic-system the same way.
- **`lib/providers/pharmacy_provider.dart`** — drugs, sale/purchase transactions, suppliers,
  and the form/drug category + storage-box name lists all now go through clinic-system;
  no Firebase/Firestore call remains anywhere in the file. The category/box lists are the
  interesting part: the server unifies the client's two separate `formCategories`/
  `drugCategories` string lists into one `pharmacy-categories` resource distinguished by a
  `type` query param — the same shape the client's own local SQLite cache already used — and
  both that resource and `pharmacy-boxes` key rows by `name` rather than a generated id, since
  a drug references its category/box by name, never by id, exactly like the old Firestore
  document-id-by-name scheme. One related fix: this provider's pending-prescriptions queue used
  to read Firestore's `prescription_history` collection directly — since prescriptions moved to
  clinic-system, that would have silently gone stale, so it now calls
  `ClinicSystemApiService.listPrescriptions` instead (one-shot fetch, refreshable via the new
  `refreshPendingPrescriptions()`).
- **`lib/providers/medical_condition_provider.dart`** and
  **`lib/providers/oral_condition_provider.dart`** — same treatment; both catalogs share the
  client's single `medical_conditions` permission (confirmed by reading
  `permission_constants.dart` — there's no separate oral-conditions permission group).
- **`lib/providers/note_provider.dart`** and **`lib/providers/todo_provider.dart`** — same
  treatment. To-dos use the client's `dashboard_todo` permission specifically; its separate
  `inventory_todo` permission group has no backing data model in the app yet, so nothing was
  wired for it.
- **`lib/providers/cosmetic_provider.dart`** — every `_firebaseSync` call replaced with the
  matching `ClinicSystemApiService` call. The interesting part is `CosmeticSession`: it's an
  abstract Dart class with 4 concrete subtypes (`LaserSession`/`BotoxSession`/`FillerSession`/
  `SkinCareSession`), each with materially different fields. `_cosmeticSessionRequestBody` in
  `clinic_system_api_service.dart` splits any subtype's `toJson()` into the server's typed
  columns (patient/price/paid/doctor/notes/type) plus everything else — the type-specific
  fields, `visits`, before/after image paths — as one opaque `details` object;
  `cosmeticSessionResponseToJson` flattens it back so `CosmeticSession.fromJson`'s own
  `type`-based dispatch still works unmodified. Packages and catalog services follow the same
  create/update pattern as lab groups (no blob needed, their fields are all typed). Settings are
  one row per clinic (`GET` returns 204 until a clinic saves once); `patientLaserDefaults` (a
  per-patient laser-settings cache that used to sync to its own Firestore collection) was folded
  into the same settings blob rather than given its own server table, since it's clinic-scoped
  convenience data, not a core record. Local file backup (`cosmetic_backup.json`) and all
  business-logic methods (`getDoctorCommissions`, `getFillerConsumption`,
  `canRequestFreeRetouch`, `isRoomFunctional`, machine/brand list setters) are unchanged.
- **`lib/providers/permission_provider.dart`** — staff-account CRUD (`addUser`/`updateUser`/
  `deleteUser`/the user list) and role templates (`updateRoleTemplate`/`getRoleTemplate`) now go
  through clinic-system's existing `/users` routes plus the new `/roles` and
  `/role-templates` routes, instead of Firestore's `users` collection and
  `SharedPreferences`-only role templates, respectively. Only a clinic's own *customizations* to
  a role template are stored server-side; a role nobody has touched yet has no row there and the
  client keeps using its own large built-in default map (`_loadRoleTemplates`'s hardcoded
  per-role permission lists) — that map was **not** duplicated on the server. `deleteUser` now
  deactivates the account server-side (`isActive: false`) rather than deleting it, since
  clinic-system has no hard-delete for staff accounts (their id may be referenced by patients,
  prescriptions, etc.); the row still disappears from this device's visible list immediately.
  `system_users_screen.dart`'s Firebase Auth auto-registration flow (a "Register in Firebase
  Auth" button plus an automatic `signUp` call after creating a user) was removed — it raced
  with reconciling the account to clinic-system's own server-generated id and served no purpose
  once creation goes through clinic-system.
- **`lib/providers/patient_provider.dart`** — `uploadImage`/`uploadRadiograph`/`replaceImage`/
  `replaceRadiograph`/`addRadiographs` still save to local device storage first (unchanged, fast
  optimistic display), then upload the same file to clinic-system's new
  `POST /clinics/{id}/patients/{id}/files` endpoint in the background and, on success, replace
  that `imagePaths`/`radiographPaths` entry with the server's file reference (a relative URL)
  instead of the local path — `deleteImage`/`deleteRadiograph` now delete the right one (local
  file vs. server file) depending on which kind of reference the entry actually is. A failed
  upload (offline, ...) just keeps the local-only entry, same graceful-degradation pattern used
  everywhere else in this migration.
- **`lib/screens/patient_details_screen.dart`** and **`lib/screens/image_comparison_screen.dart`**
  — every `Image.file(File(path))` call site for a patient photo/radiograph now goes through a
  small helper (`_patientFileImage`/`_comparisonImage`) that renders `Image.network` (with an
  `Authorization` header) for a clinic-system file reference, or `Image.file` for anything still
  local — using `ClinicSystemApiService.isRemoteFileRef` to tell the two apart.

## Known limitations of this pass

- **No realtime patient updates.** clinic-system has no WebSocket/SSE endpoint yet, so
  `PatientProvider`'s old Firestore live-query listener is now a no-op; the patient list only
  refreshes when explicitly re-fetched (login, pull-to-refresh, screen re-entry). Documented as
  a known gap in `clinic-system/README.md`'s "القادم" section, not an oversight.
- **No pagination.** `GET /clinics/{id}/patients` (and `GET /clinics/{id}/prescriptions`)
  returns the whole clinic's list in one call. Fine for a single clinic's realistic
  patient/prescription count; would need real pagination before that stops being true.
- **No permanent patient deletion.** clinic-system only supports archiving (`isArchived`), by
  design — `hardDeletePatient` now only clears the local cache; the record still exists on the
  server unless separately archived via `deletePatient`/`archivePatient`.
- **`Image.network(url, headers: ...)` for a patient photo/radiograph uses a snapshot of the
  current access token.** If that token has expired by the time the widget actually fetches the
  image, the request 401s and the image just fails to load — unlike every JSON API call, image
  loading doesn't go through `ClinicSystemApiService._authorized`'s refresh-and-retry. In
  practice a screen navigation usually makes some other authorized call first, refreshing the
  token before the image loads; a genuinely robust fix would mean a custom `ImageProvider` that
  retries through `_authorized`, which wasn't built here.
- **The printed/PDF patient report (`patient_report_screen.dart`) only embeds photos/radiographs
  that exist as a local file on the device generating the report.** `_pwImageWidget` already
  guarded on `file.existsSync()` before this change, so a clinic-system file reference (uploaded
  from a different device) just renders as an empty placeholder box in the PDF — no crash, but
  no image either. Fetching those bytes over HTTP before embedding would fix it; not built here,
  since the report generator is synchronous and out of this pass's scope (patient photos/
  radiographs' upload/display, not printing).
- **Patient photos/radiographs and a user's profile image upload to clinic-system; a cosmetic
  session's before/after images and a pharmacy drug's `imagePath` are still local-device-only
  paths** (see `clinic-system/README.md`'s "القادم" section) — deliberately out of scope for this
  pass; `PatientFileService`/`PatientFileStorage` (and now `UserProfileImageService`/
  `UserProfileImageStorage`) on the server are written generically enough to extend to them
  later without redesigning anything.
- **A user's avatar (`ClinicUser.profileImage`) now uploads to clinic-system instead of Google
  Drive.** `PUT`/`DELETE /api/v1/clinics/{clinicId}/users/{id}/profile-image` allow the user
  themself or a `system_users` admin to manage it (checked by hand in
  `UserProfileImageRoutes.kt`, not `requirePermission`'s single-feature-code model, since every
  active account — regardless of permissions — must be able to manage its own avatar); `GET` is
  open to any active member of the same clinic, matching how avatars are already shown in
  `system_users_screen.dart`'s staff list. `profile_screen.dart`'s `_pickAndUploadAvatar` calls
  `PermissionProvider.updateProfileImage(userId, File)` (now an actual upload, returning success/
  failure, not a local-only field write), and `profile_screen.dart`/`login_screen.dart`/
  `settings_screen.dart` all render it via `Image.network` + `ClinicSystemApiService
  .fileAuthHeaders`, same convention as patient photos — subject to the same token-snapshot
  caveat noted above. `GoogleDriveService` itself is untouched and still used for its other
  purposes (backups, ticket header/footer images, printing settings).
- **`PermissionProvider`'s own background session-refresh (`initialize()`/`reAuthenticate()`)
  still calls Firebase's `cloudLogin`.** This is a *different* code path from the login screen —
  a silent revalidation attempt on app relaunch — and was deliberately left alone rather than
  restructuring the large, central `PermissionProvider` without being able to compile/test the
  result. For an account created only through clinic-system (no matching Firebase Auth user),
  this silent attempt will fail and get caught — harmless, since app-level gating
  (`AuthWrapper`) checks `PermissionProvider.currentUser` (the locally cached profile), not
  Firebase's session state. Fully removing Firebase from that provider is a reasonable next
  step, just a separate one.
  **New risk this creates**: that same code path calls `updateUserId(_currentUser.id,
  firebaseUid)` when a Firebase session exists, which would silently swap the current user's id
  away from clinic-system's own server-assigned one — any later `updateUser`/`deleteUser` call
  for that account would then target a stale id and 404. This was a pre-existing interaction
  (the same call existed before this pass), just newly consequential now that user CRUD is
  clinic-system-backed rather than Firestore-backed; not fixed here for the same
  don't-touch-what-can't-be-tested reason as the rest of that method.
- **A user synced down to a second device has no usable cached password there.**
  clinic-system never returns a plaintext password (only a bcrypt hash), whereas the old
  Firestore documents carried it in the clear — so `_fetchUsersFromApi`/
  `syncWithCloudBidirectional` preserve whatever password this device already has cached for an
  existing account, but a brand-new account pulled down for the first time has an empty one
  until it logs in here itself. Affects local/offline login matching only, not clinic-system's
  own JWT login.
- **This was written and reviewed without a Flutter/Dart SDK available in the environment that
  made these changes** — no `flutter analyze` / `flutter pub get` / `flutter test` was run.
  Every edit was checked manually (brace/paren balance, JSON field names cross-checked
  line-by-line against clinic-system's actual DTOs, import correctness) but **run
  `flutter analyze` and `flutter pub get` before trusting this to build.**

## Server-side change that came with this

`clinic-system`'s `POST /clinics/{id}/patients` now accepts an optional `id` in the request
body. This app generates a patient's UUID client-side before it's ever synced anywhere (so it
can render an optimistic local list entry immediately) — the server needs to accept that same
id rather than minting its own, or every later update would 404 against an id the server never
issued. See `clinic-system/patients/.../PatientService.kt`.
