# Multi-window (per-doctor) queue + TV display — implementation plan

> Status: **implemented** (backend + frontend, see the commits adding `QueueWindow*` to
> `clinic-system` and `queue_window.dart`/the window UI to `clinic-app`). Backend verified with
> `./gradlew test`; on-device testing per the Verification section below (steps 2-5) still needs a
> real device/tablet pass — not possible from this sandboxed environment.

## Context

Today `clinic-app`'s Queue feature (`queue_screen.dart` + `queue_provider.dart`) is a single
flat waiting list per clinic, with a "receiver mode" that turns a device into a fullscreen
TV/speaker showing only the one ticket currently being announced (or a generic "please wait"
screen) — there's no concept of multiple doctors/counters, no visible waiting-list on the TV,
and no "clinic status" (cleaning/break/etc.).

The request: named queues per window/doctor (free-text names like "Window 1" or "Doctor 1",
created manually by clinic staff — not tied to a login), each showing who's waiting, who's
being served, and an operational status (cleaning/waiting/etc.), with an animated cycling list
of waiting patients. The TV display should be configurable as either one standalone window's
display or a shared dashboard of all windows. Per explicit direction from the clinic owner,
this display lives inside the existing Queue feature/screen rather than a new separate route.

## Data model

New concept: **QueueWindow** — a named lane clinic staff create manually (not linked to a
`ClinicUser`/doctor account). Each `QueueEntry` optionally belongs to one window (nullable
`windowId`, unassigned = general pool), mirroring the existing denormalized
`doctorId/doctorName` pattern already used on `Appointment`
(`clinic-system/appointments/src/main/kotlin/com/clinicsystem/appointments/Appointment.kt:11-30`).

`QueueWindow` fields: `id, clinicId, name, sortOrder, status, statusNote, currentEntryId,
createdAt, updatedAt`. `status` is a fixed preset (`waiting|serving|cleaning|break|closed`) with
an optional free-text `statusNote`. `currentEntryId` is a denormalized ref to the ticket
currently being served at that window (nullable).

## Backend (clinic-system)

New module content lives in the existing `:queue` module (same as `QueueEntry`):

- `QueueWindow.kt`, `QueueWindowsTable.kt` (table `queue_windows`), `QueueWindowRepository.kt`
  (interface) + `ExposedQueueWindowRepository.kt`, `QueueWindowService.kt` — mirror the exact
  shape of `QueueEntry.kt` / `QueueEntriesTable.kt` / `QueueEntryRepository.kt` /
  `ExposedQueueEntryRepository.kt` / `QueueEntryService.kt`. Service methods: `createWindow`,
  `listWindows(clinicId)`, `getWindow`, `updateWindow(name, sortOrder)`, `updateStatus(status,
  note)`, `callEntry(entryId)` (sets `currentEntryId`), `deleteWindow`.
- Extend `QueueEntry`/`QueueEntriesTable`/repo/service with a nullable `windowId: String?`
  field and an `assignWindow(entryId, windowId)` service method.
- Migration `V23__queue_windows.sql` (next version after 22, confirmed via
  `grep -rn "MigrationEntry(version" clinic-system`): `CREATE TABLE queue_windows (...)` +
  `ALTER TABLE queue_entries ADD COLUMN window_id TEXT NULL;` — same style as the existing
  `ALTER TABLE ... ADD COLUMN ... NULL` precedent in
  `identity/src/main/resources/db/migration/V17__user_profile_image.sql`. Register it in
  `QueueMigrations.kt`'s `entries` list.
- DTOs in `api/src/main/kotlin/com/clinicsystem/api/dto/QueueDtos.kt`: add `windowId` to
  `CreateQueueEntryRequest`/`QueueEntryResponse`; add `CreateQueueWindowRequest`,
  `UpdateQueueWindowRequest` (name/sortOrder), `UpdateQueueWindowStatusRequest`
  (status/statusNote), `CallAtWindowRequest` (entryId), `QueueWindowResponse`.
- New `api/src/main/kotlin/com/clinicsystem/api/routes/QueueWindowRoutes.kt`, same
  permission/access pattern as `QueueRoutes.kt` (`requirePermission(..., "queue")` +
  `requireClinicAccess`):
  - `GET /api/v1/clinics/{clinicId}/queue-windows`
  - `POST .../queue-windows`
  - `PUT .../queue-windows/{id}` (rename/reorder)
  - `PUT .../queue-windows/{id}/status`
  - `PUT .../queue-windows/{id}/call` (marks the entry called + sets `currentEntryId`)
  - `DELETE .../queue-windows/{id}` (nulls `window_id` on its entries first, then deletes)
  - All mutations call the existing `broadcastRefresh(clinicId, "queue_updated")`
    (`api/src/main/kotlin/com/clinicsystem/api/realtime/RealtimeEvent.kt`) — reusing the same
    event the client already listens for, so no client-side event-type changes are needed.
  - Add `PUT /api/v1/clinics/{clinicId}/queue/{id}/window` to (re)assign an existing entry to a
    window in `QueueRoutes.kt`.
- Wire everything in `Application.kt` (`queueWindowService = QueueWindowService(...)`,
  `queueWindowRoutes(...)`, add the new migration to the combined list) — same pattern as every
  other service/route pair already wired there.
- Add a small `QueueWindowServiceTest.kt` next to the existing
  `queue/src/test/kotlin/com/clinicsystem/queue/QueueEntryServiceTest.kt`, mirroring its style.

## Frontend (clinic-app)

- `lib/models/queue_window.dart` (new): `QueueWindow` model with `toJson`/`fromJson`, a
  `QueueWindowStatus` enum (`waiting|serving|cleaning|break|closed`).
- `lib/models/queue_item.dart`: add nullable `windowId` field (`toJson`/`fromJson`/`copyWith`).
- `lib/services/clinic_system_api_service.dart`: add `listQueueWindows`, `createQueueWindow`,
  `updateQueueWindow`, `updateQueueWindowStatus`, `callAtQueueWindow`, `deleteQueueWindow`,
  `assignQueueEntryWindow`, following the exact `listQueueEntries`/`createQueueEntry` pattern
  already there (`services/clinic_system_api_service.dart:522-563`).
- `lib/providers/queue_provider.dart`:
  - Add `List<QueueWindow> _windows`, fetched alongside entries in `_fetchQueue()` (rename to
    also pull windows — same single `"queue_updated"` refetch trigger at
    `queue_provider.dart:155-160`).
  - CRUD wrappers (`createWindow`, `renameWindow`, `reorderWindow`, `setWindowStatus`,
    `deleteWindow`) each calling the API then re-fetching/broadcasting, matching
    `addToQueue`/`markAsCalled`/`removeFromQueue`'s existing try/catch + `syncQueueRemote()`
    pattern (`:594-689`).
  - `callNextAtWindow(String windowId)`: finds the next uncalled entry for that window ordered
    by `sequenceNumber` (falling back to the unassigned pool if the window has none), calls the
    existing `markAsCalled` flow plus the new "set window's current entry" API call, and returns
    the `QueueItem` so `queue_screen.dart` can feed it into the existing `_speak(...)` TTS flow
    exactly like the current per-item call button does (`queue_screen.dart:661-669`).
  - Extend `syncQueueRemote()` (`:964-969`) and the `syncQueue` remote-command handler
    (`:238-241`) to also carry/consume `'windows': [...]` in the same payload map — no new
    `RemoteCommandType` needed since `RemoteCommand.data` is already a free-form map
    (`lib/models/remote_command.dart`).
  - New setting `tvDisplayWindowId` (nullable String; `null` = shared/all-windows mode),
    persisted via `SharedPreferences` next to the other receiver settings (`:495-504`).
- `lib/screens/queue_screen.dart`:
  - Above the existing ticket list, add a horizontal row of window cards (name, status badge,
    current-serving ticket, "Call Next" button, popup menu for rename/status/delete) plus a "+"
    to create a window. Add a window filter chip row (`All / <window names> / Unassigned`)
    that filters the existing `ListView.builder` (`:645-709`) by `windowId` — keeps the current
    list UI intact rather than restructuring it into nested per-window lists.
  - Add a window picker (dropdown, optional) to the existing add-patient card
    (`:587-631`) so a new ticket can be pre-assigned to a window.
  - Add the TV display-mode picker (shared vs. one specific window) to `_showSettings()`
    (`:217-524`), right next to the existing `receiver_appearance` section — persists via
    `updateSettings`/new provider setter.
  - Rewrite `_buildFullscreenReceiver` (`:845-937`):
    - Standalone mode (a window selected): header = window name + status badge (colored by
      status, with the optional note), the existing big current-ticket number/name display
      sourced from that window's `currentEntryId`, and a new small `_WaitingCarousel` widget
      below it — a `Timer`-driven `AnimatedSwitcher`/`PageView` auto-advancing every ~4s through
      the window's next waiting names, which is the "animation for flipping between patients"
      that was asked for.
    - Shared mode (no window selected): a `GridView` of window cards, each a smaller version of
      the standalone layout (name, status, current patient, mini waiting carousel).
- `lib/providers/l10n_provider.dart`: add matching AR/EN key pairs (`queue_window`,
  `add_window`, `window_name`, `window_status_waiting/serving/cleaning/break/closed`,
  `window_status_note`, `call_next`, `assign_window`, `unassigned`, `tv_display_mode`,
  `tv_display_all_windows`, `delete_window_confirm`, ...) in the same flat-map style already
  used for the existing `queue_title`/`active_queue` keys (`l10n_provider.dart:304-309`,
  `:1582-1587`).

## Decisions already made (don't re-ask)

- Windows are free-text names created manually by clinic staff — **not** tied to a doctor
  login/account.
- The TV/kiosk display extends the existing Queue screen's receiver mode
  (`queue_screen.dart`'s `_buildFullscreenReceiver` + `QueueProvider`'s LAN
  `RemoteSyncService`/`RemoteCommand` machinery) — no new standalone authenticated screen.
- Window status is a fixed preset list (`waiting|serving|cleaning|break|closed`) plus an
  optional free-text note.

## Verification

1. Backend: `./gradlew :api:test` (existing suite + new `QueueWindowServiceTest`) must pass.
2. Rebuild `clinic-host` (bundles `clinic-system` via composite build) and reinstall on the
   tablet; rebuild `clinic-app` and reinstall.
3. On-device: create two windows ("شباك 1", "شباك 2"), add a couple of patients assigning them
   to different windows, call next on each, confirm status changes persist and the ticket list
   filter chips work.
4. Enable receiver mode, pick "standalone" on one window and confirm the fullscreen view shows
   that window's current ticket + an auto-cycling waiting list; switch to "shared" mode and
   confirm the grid shows all windows with their own current ticket/status.
5. Confirm a second logged-in device (non-receiver) sees the same window state after
   creating/calling on the first, via the existing `queue_updated` realtime refresh — no manual
   refresh needed.
