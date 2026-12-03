# Clinic Host (Desktop) — Windows/Linux/macOS server platform for clinic-system

A small desktop tray application whose entire job is to run
[`clinic-system`](../)'s Ktor backend on an always-on PC, so
[`clinic-app`](../../clinic-app/) (the Flutter client) can talk to it over the clinic's Wi-Fi —
the same role [`clinic-host`](../../clinic-host/) plays on Android, for a clinic that would
rather keep a small PC running the server than a phone/tablet. It speaks the exact same LAN
discovery protocol as clinic-host, so existing clients find either kind of server with zero
changes on their side.

## Why this needed none of clinic-host's Android workarounds

`clinic-system` defaults (`org.sqlite.JDBC` + HikariCP pooling) are written for a normal desktop
JVM — Android needed a custom SQLite JDBC driver and pooling disabled only because Android's ART
runtime ships an incomplete `java.sql.Connection` (see `AppConfig`'s doc comments on
`jdbcDriverClassName`/`useConnectionPool`). None of that applies here: this module uses
`startServer()` with its plain defaults, unmodified. Confirmed by actually running it — real
HikariCP pooling over the real `org.sqlite.jdbc4.JDBC4Connection`, not a workaround.

What this module *does* add, matching clinic-host's polish level instead of clinic-system's bare
`java -jar` entry point:

- **`Main.kt`** — boots the server the same way `ClinicHostForegroundService` does on Android,
  then shows a system tray icon (port/LAN address, copy admin login, settings, exit). Falls back
  to a headless, log-only mode (identical to clinic-system's own plain-JVM `main()`) if no
  desktop session is available (e.g. run under a service wrapper or over SSH).
- **`DesktopSettingsStore`** — port, admin email, AI toggle/API key, and two secrets generated
  once per install (JWT signing secret, admin bootstrap password) — never clinic-system's
  well-known dev defaults. Persisted as a plain properties file under
  `<user.home>/.clinic-host/config.properties`, protected only by the OS's per-user file
  permissions (no Android-Keystore-equivalent on desktop JVM without a native DPAPI binding,
  which isn't justified for a PC kept in a back office rather than a tablet in a waiting room).
- **`DiscoveryResponder`** — a byte-for-byte match of clinic-host's Android UDP discovery
  responder (port 47811, `CLINIC_HOST_DISCOVER_V1` magic string, same JSON reply shape).
- **`MdnsAdvertiser`** — advertises this machine as `clinic-host.local` over multicast DNS (via
  [JmDNS](https://github.com/jmdns/jmdns), pure Java, no native Bonjour/Avahi binding needed).
  `DiscoveryResponder` answers "what's your current IP" each time a client asks, which is right
  for first-time setup but doesn't help anyone who bookmarked an old IP directly after a DHCP
  lease changed it — the fixed `.local` hostname is the "static DNS" counterpart to that, and is
  shown in the tray menu (and the headless-mode log line) next to the current LAN address.
  Verified with a real multicast DNS query on the wire, not just a log line — see below.
- **`StartupManager`** — a "Start with Windows" tray checkbox, implemented by dropping a `.bat`
  launcher in the per-user Startup folder (no admin rights needed, unlike a real Windows
  Service). **Defaults to on**: `DesktopSettingsStore.autoStartOnBoot` defaults to `true`, and
  `main()` applies it on every launch (registering the launcher immediately on a fresh install,
  and re-registering it if it was ever externally removed while the preference stayed on) — a
  clinic station is meant to be always-on, so this is the out-of-the-box behavior, not an opt-in
  step someone has to remember.
- **SMS**: defaults to `NoOpSmsSender`. A typical PC has no SIM/cellular radio, so server-side SMS
  (see `:core`'s `SmsSender`) always reports unavailable here, same as any other clinic-host
  install without a SIM — the Flutter client already falls back to device-local SMS/WhatsApp in
  that case. Sending real SMS from this platform would need a USB/Bluetooth GSM modem driven over
  AT commands; nobody has asked for that yet, so it isn't built.
- **No visible console window**: `build.gradle.kts` patches the generated Windows `.bat` (see its
  `startScripts` task) to launch via `javaw.exe` instead of `java.exe` (the same JVM, but a
  Windows GUI-subsystem binary with no console of its own) and to `start ""` that invocation so
  the launching `cmd.exe` doesn't block and stay visible for the server's whole lifetime either.
  `StartupManager`'s Startup-folder launcher inherits this automatically, since it just
  re-invokes whatever command started the current process. The `jpackageWindows` MSI needs no
  equivalent fix — `jpackage` already defaults to a console-less launcher.
- **`TailscaleManager`** — reads this machine's Tailscale status (installed? connected? what's
  its Tailscale IP?) by shelling out to `tailscale ip -4` (Tailscale's own CLI, resolved via
  `PATH` or its well-known `%ProgramFiles%` install location), and shows it in the tray menu and
  headless-mode log line next to the LAN/mDNS addresses — a Tailscale-connected address is
  reachable from outside the clinic's own LAN, unlike either of those. This needs nothing like
  clinic-host's Android `TailscaleReconnectAccessibilityService`, which exists only because
  Android has no cross-app API to even ask another app's VPN status, let alone drive it — a
  proper CLI makes the whole workaround unnecessary.
- **`TailscaleInstaller`** — installs and configures Tailscale itself, not just reads its status:
  downloads the current stable Windows MSI (looked up via `pkgs.tailscale.com`'s JSON endpoint,
  since Tailscale doesn't publish a fixed "latest.msi" name), runs it silently with
  `TS_UNATTENDEDMODE=always` (so the tunnel stays up without a signed-in Windows user — what a
  clinic station needs) and `TS_NOLAUNCH=1`, then — if an optional auth key is saved in Settings
  (`DesktopSettingsStore.tailscaleAuthKey`, generated from the clinic's own Tailscale admin
  console; this app never invents one) — runs `tailscale up --authkey=...` to connect it fully
  unattended. Without a key, it still installs Tailscale and opens its own GUI for a one-time
  manual sign-in. Offered once as a yes/no dialog the first time this app ever runs on a machine
  (see `main()`'s `isFirstRun` check) and, at any time after, from the tray menu's
  "Install & Configure Tailscale.../Connect Tailscale..." item — deliberately never automatic or
  silent beyond that explicit confirmation: installing third-party software isn't something to do
  without asking, and Windows shows its own UAC elevation prompt for the `msiexec` step regardless
  of anything this code does.

## Managed mode (the Windows control panel)

[`clinic-host-windows/`](../../clinic-host-windows/README.md) ships this module as "Azo Clinic Host":
an Arabic WinForms control panel (`AzoClinicHost.exe`) starts it with `CLINIC_HOST_MANAGED=1` and
`CLINIC_HOST_HOME=<data folder>`. In that mode `Main.kt` shows no tray icon or dialogs, skips
`StartupManager` and the Tailscale offer (the panel owns start-with-Windows), takes the panel's
ports/HTTPS/host-name settings from environment variables, and hands over to `ManagedMode`, which
stops cleanly on a `stop.request` file and writes a consistent database copy (`VACUUM INTO`) on a
`backup.request` file. With `LOCAL_HTTPS=true` the server's own `azo-clinic.local` responder is
used instead of `MdnsAdvertiser`.

## Running it

```bash
./gradlew :desktop-host:run              # dev loop, from source
./gradlew :desktop-host:installDist      # build/install/desktop-host/{bin,lib} — a runnable
                                          # folder with generated bin/desktop-host(.bat) launcher
                                          # scripts; needs a JRE installed on the target machine
```

## Packaging a real Windows installer

```bash
./gradlew :desktop-host:jpackageWindows
```

This must be run **on an actual Windows machine** with the WiX Toolset installed (jpackage's
`--type msi` dependency) and a JDK 14+ — `jpackage` always targets the OS it runs on, there is no
cross-compiling a Windows installer from Linux/macOS. It bundles a private JRE into the installer,
so the clinic never needs to install Java separately. On any other OS this task is a no-op (see
its `onlyIf` in `build.gradle.kts`); use `installDist`/`distZip` there instead.

## What was actually verified, and what wasn't

Verified end-to-end on Linux (this repo's sandbox has no Windows/GUI environment): built,
started via the generated `installDist` launcher, ran real migrations against a real SQLite file
through real HikariCP pooling, bootstrapped the default admin account, served an authenticated
API request correctly, responded to a UDP discovery probe with the exact JSON clinic-app expects,
correctly fell back to headless mode with no display attached, and answered a real raw mDNS query
for `clinic-host.local` sent over actual multicast UDP (not just a log line claiming success).

Also confirmed the generated `bin/desktop-host.bat` itself: after a clean `installDist` rebuild,
it correctly references `javaw.exe` everywhere `java.exe` used to appear, and its actual server
invocation line is wrapped in `start ""` — by inspecting the generated file's text directly, not
by running it, since this sandbox can't run a Windows binary.

`TailscaleManager` was verified against the one case this sandbox can actually exercise —
Tailscale genuinely not installed here — and it correctly reported that. Worth calling out: the
first version of the status-line code got this exact case wrong (it said "installed but not
connected" for a machine with no Tailscale at all, because the message-formatting function
conflated "not installed" with "installed but disconnected"), caught only by actually running it
and reading the log rather than by inspecting the code. The connected/disconnected-while-installed
branches couldn't be exercised without a real Tailscale install.

`TailscaleInstaller`'s Windows-only guard was verified to fail fast (under 0.25s, via a temporary
test, since removed) without touching the network on this non-Windows sandbox — important given
this sandbox's network egress to tailscale.com/pkgs.tailscale.com is blocked outright (confirmed
directly with `curl`, not assumed), so nothing past that guard (the JSON version lookup, the MSI
download, `msiexec`, `tailscale up`) could be exercised at all here. Every detail there — the MSI
property names (`TS_UNATTENDEDMODE`, `TS_NOLAUNCH`), the `?mode=json` lookup endpoint,
`tailscale up`'s flags — is based on Tailscale's own published Windows MSI deployment docs and
corroborating community tooling, not a real run.

**Not verified**: the actual system tray icon/menu, the Swing settings dialog, the
"Start with Windows" `.bat` launcher (`StartupManager.isSupported()` correctly no-ops on Linux
since there's no `APPDATA`, but the launcher it would write was never exercised on a real Windows
Startup folder), whether `javaw.exe`/`start ""` genuinely produce zero visible window flash on a
real Windows machine, the `jpackageWindows` MSI output, `TailscaleManager`'s connected/
installed-but-disconnected states, and all of `TailscaleInstaller`'s actual install/configure
behavior (the download, the MSI properties, `tailscale up`, the UAC prompt, the "sign in from its
tray icon" fallback) — none of these can be exercised without a real Windows desktop session
and/or a real Tailscale install and working internet access, which this environment doesn't have.
Review `Main.kt`/`StartupManager.kt`/`TailscaleManager.kt`/`TailscaleInstaller.kt` before relying
on them, and test on a real Windows machine before rolling this out to a clinic — this last piece
especially, since it downloads and silently runs a third-party installer.
