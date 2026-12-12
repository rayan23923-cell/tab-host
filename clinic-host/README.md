# Clinic Host — Android server platform for clinic-system

A small Android app whose entire job is to run [`clinic-system`](../clinic-system/)'s Ktor
backend *on the clinic's own tablet*, so [`clinic-app`](../clinic-app/) (the Flutter client)
can talk to it over the clinic's Wi-Fi instead of a machine somewhere else on the internet. It
is a **server host**, not a competing UI — there is no patient list or prescription screen here,
only a status dashboard and setup for the server itself.

This is a brand-new project, not a revival of the old `host-app/`/`client-app/`/`tv-app`
prototype from this repo's first iteration — those three directories never got past an empty
`AndroidManifest.xml` each and are unrelated to clinic-system's data model or API.

## Why a composite build, not a copy

`settings.gradle.kts` does:

```kotlin
includeBuild("../clinic-system")
```

and `host/build.gradle.kts` depends on `com.clinicsystem:api:1.0.0`. Gradle's automatic
dependency substitution resolves that coordinate to `clinic-system`'s own `:api` project
(its `group`/`version` are set for exactly this purpose in `clinic-system/build.gradle.kts`)
and compiles it from source as part of this build. Practically: this app always runs whatever
`clinic-system`'s own test suite has already exercised, with zero version-skew risk and no
publish-a-jar step — a change to `clinic-system` is picked up here the next time this project
builds, nothing to keep in sync by hand.

## Two modules: `host` (library) and `app` (standalone shell)

All of this app's code, UI and resources live in **`host/`**, an Android *library* module.
**`app/`** is only a thin application shell around it (`applicationId` still
`com.clinichost.app`, so tablets already running the standalone app update in place).

The split exists so the same server can also be **bundled inside `clinic-app`'s APK**:
`clinic-app/android/settings.gradle.kts` includes `../../clinic-host/host` as its own
`:clinic_host` project (plus `clinic-system` as a composite build), so installing the clinic app
alone gives the clinic both apps — the Flutter client and a second **"Clinic Host"** launcher
icon for the server, from one file. The server never starts on its own on a device where nobody
opens that icon and taps Start (or enables auto-start), so doctors' phones and TVs are unaffected.

Because the library's resources are merged into `clinic-app` as well, every resource name in
`host/` is prefixed `clinic_host_` (an unprefixed `app_name`/`ic_launcher` would be silently
overridden by the Flutter app's own), and the startup work that used to sit in a custom
`Application` class now runs from `ClinicHostInitProvider` — an app can only have one
`Application`, and in `clinic-app` it's Flutter's.

### The server is its own app now; moving a bundled server out

The server is meant to run from the standalone app (`com.clinichost.app`), with its own releases
and updates, apart from the clinic app's. The clinic app's default edition no longer bundles it.
The old "clinic + server" edition (`azo-clinic-<version>.apk`, feed `latest.json`) is still built
only so a device whose server runs inside the clinic app keeps it through updates until it moves.

Moving is one tap, with no data copied by hand (`service/ServerMove.kt`):

1. In the clinic app's **Clinic Host** icon, the card «السيرفر صار تطبيقاً مستقلاً» installs the
   standalone app from its feed (`latest-server-android.json`; Android asks to confirm) and opens it.
2. The standalone app asks the clinic app, through `ServerMoveProvider` (only apps signed with the
   clinic key may call it), to stop its server and hand over every setting, secrets included (port,
   admin login, HTTPS, hotspot, tunnel, SMS control and the JWT secret, so nobody is logged out).
   It then copies the database, uploads and certificates, backs up any data it already had,
   restores, and starts the server on the same port.
3. The clinic app keeps its old copy of the data untouched but never starts its bundled server
   again (a marker file in its files folder), and its next update installs the clinic-only edition
   (`AppEdition.decide`). If anything fails before the end, the clinic app's server starts again.

The standalone app refuses to take over a server newer than itself (it asks to be updated first).
A device that was set up by hand can still use backup and restore as before.

## What's in the app

- **`ClinicHostForegroundService`** — calls `clinic-system`'s `startServer(config)` (already a
  non-blocking call designed for exactly this, per `Application.kt`'s own doc comment) from
  inside a foreground service, so the server keeps running with the screen off or the app UI
  closed. Publishes its live status (`Stopped` / `Starting` / `Running(port, lanAddresses)` /
  `Failed(message)`) as a `StateFlow` the UI observes.
- **`ServerSettingsStore`** — port, admin login email/username, hotspot name/password, auto-start-on-boot,
  and two secrets generated once per install and stored in an Android Keystore-backed encrypted file: the
  JWT signing secret and the admin bootstrap password. Neither is ever the well-known
  `dev-insecure-secret-change-me` / `admin-change-me` defaults `clinic-system` falls back to —
  a real per-install secret matters here in a way it doesn't for a JVM deployment, since this
  device can be physically picked up in a waiting room.
- **`AdminAccountClient`** — renames the admin account or changes its password by calling the
  running server's own HTTP API over loopback. Needed because the bootstrap admin is only ever
  created once (see `AdminBootstrap.ensureAdminExists`); after that, editing
  `ServerSettingsStore`'s cached email/password no longer touches the real account, so this goes
  through the actual `/api/v1/clinics/{clinicId}/users/{id}` and `/api/v1/auth/change-password`
  endpoints instead, then updates the local cache to match on success.
- **`BootReceiver`** — restarts the service on device boot if auto-start is enabled.
- **`MainActivity`** (Jetpack Compose) — start/stop, the LAN address(es) + port to type into
  `clinic-app`'s settings screen, a port field, an auto-start toggle, an admin account section
  (rename username/email, change password — both go through `AdminAccountClient`, not just this
  screen's local settings), an optional custom hotspot name/password (Android 11+; older devices
  keep Android's auto-generated one), and live status + a fix action for battery optimization and
  background-activity restriction (recommended — without these, Android can pause the server
  after the screen's been off a while, disconnecting every other device on the network).

## ⚠️ The one thing that needs verifying on a real device

`clinic-system`'s `:database` module defaults to `org.xerial:sqlite-jdbc` as its JDBC driver —
a driver whose native binaries target desktop OSes (glibc-based Linux, macOS, Windows) and do
**not** load on Android's ART runtime / Bionic libc. This was a real, load-bearing gap in
running clinic-system's server code unmodified inside an Android process, not a detail to
paper over:

- `AppConfig` gained a `jdbcDriverClassName` field (env override `JDBC_DRIVER_CLASS_NAME`,
  defaulting to `org.sqlite.JDBC` so every existing JVM deployment of `clinic-system`/`server/`
  is unaffected), and `DataSourceFactory` now reads it instead of hardcoding the xerial driver.
- `ClinicHostForegroundService` overrides it to `org.sqldroid.SQLDroidDriver` — the
  [SQLDroid](https://github.com/SQLDroid/SQLDroid) driver wraps Android's built-in native SQLite
  behind the standard `java.sql.Driver` interface, which is what Exposed/HikariCP expect.

**This pairing (Exposed's JDBC access patterns + a single-connection HikariCP pool + SQLDroid)
has not been run once** — there is no Android SDK or emulator in the environment that wrote this
project, only a JVM. Before trusting this on a real clinic device:

1. Build with a real Android SDK (`./gradlew :app:assembleDebug` — no `gradlew` is checked in
   here for the same reason `server/`'s original doc gives: generating the wrapper needs
   `services.gradle.org`, unavailable in this environment; run `gradle wrapper` once, or open
   the folder directly in Android Studio).
2. Install on a device or emulator, start the server from the app, and confirm
   `clinic-app` can actually log in and fetch/create a patient or prescription against it.
3. If SQLDroid doesn't hold up under real use, the fallback is either swapping specific
   repositories (`ExposedPatientRepository`, `ExposedPrescriptionRepository`, ...) for a
   Room/`androidx.sqlite`-backed implementation per module, or running `clinic-system` as a
   separate JVM process the Android app supervises (e.g. via Termux-style packaging) instead of
   in-process — both are larger changes than this pass, so they're deliberately not done
   speculatively here.

## Setup on a real clinic tablet

1. Install this app on the tablet that will stay on and connected to the clinic's Wi-Fi.
2. Open it, grant the notification permission, and tap **Disable battery optimization for this
   app**.
3. Tap **Start server**. The status card shows the address to type into `clinic-app`'s
   `ApiConfig` (`http://<address>:8080` by default).
4. Reveal the generated admin email/password once and use it to log in from `clinic-app` the
   first time; create real staff accounts from there and stop using the bootstrap admin day to
   day. To rename the bootstrap admin or change its password later, use the **Admin account**
   section in Advanced mode — it updates the real account on the server, not just this screen.

## Standalone server app: releases and self-update

The standalone app (`app/`, `com.clinichost.app`) is built and signed with the clinic key by
`.github/workflows/clinic-host-windows.yml` (job `android`) and published together with the
Windows server as `server-v<version>` (`azo-clinic-host-android-<version>.apk`); its version is
the clinic app's version plus the workflow's run number, and `versionCode` is the run number.
`server-latest/latest-server-android.json` is the feed `update/ServerUpdater.kt` reads.

"Server updates" (advanced settings) / «تحديث السيرفر» (simple dashboard): check, update now, and
automatic updates (on by default: checks every 6 hours, downloads at once, installs at 3 AM or
at once). Before installing it stops the server and makes a backup; `PackageReplacedReceiver`
starts the server again on the new version. Android asks "Update this app?" the first time (the
app becomes its own installer after that, so later updates on Android 12+ need no tap).
All of this is a no-op inside clinic-app, whose bundled server updates with the clinic app.
The standalone app keeps its own database: a bundled server moves to it as described above.
