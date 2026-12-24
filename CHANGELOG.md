# Changelog

All notable changes to MOROW will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

### Changed

- Council open data: Brent is now shown as open. The council confirmed in November that its rights of way data can be used under the Open Government Licence.
- Sharing a phone: each person now sees only their own walks and walked paths. Yours stay on the phone when you log out, and come back when you sign in again. The backup file still holds everyone's walks, and now records whose each one is.
- Walks already on the phone belong to whoever is signed in when this version first opens. If nobody is, MOROW asks the next person who signs in whether the walks are theirs.
- Each trace MOROW uploads to OpenStreetMap now carries one more tag, `morow-walk-` followed by the walk's ID, so MOROW can recognise its own uploads later.
- MOROW now asks OpenStreetMap for one more permission: to read your GPS traces. It needs this to check whether a walk is already on OpenStreetMap, so the same walk isn't uploaded twice. If you're already signed in, you're asked to sign in again once when this version first opens; choose Not now if you have no signal, and MOROW asks next time. Your walks stay on the phone.

### Fixed

- On a weak signal, OpenStreetMap could save a walk without its answer reaching the phone, and MOROW then uploaded the same walk again. Before trying a walk again, MOROW now looks in your list of traces: if the walk is there, nothing is sent. If the list can't be read, MOROW waits and tries again later.
- After a change of person on the same phone, the first person's unsent walks were uploaded to the second person's OpenStreetMap account, and walks they had deleted could stay on MOROW's server. Both now wait until their owner signs in again.
- Logging out now signs you out of MOROW's own server as well as OpenStreetMap. Before, the next person to sign in on the same phone could see the first person's walked paths from the server, and have their own walks saved to that account.

## [0.8.29] - 2026-12-12

### Added

- Recording with the screen locked: Android's default battery setting can pause GPS while the screen is locked, which leaves long straight lines in a walk. The first time you record, MOROW now asks once whether it may keep recording; Allow opens Android's own request, and recording starts whichever you choose. A new Settings section shows whether it's allowed, with a button to allow it or change it later.

### Changed

- MOROW has moved from Codeberg to GitHub: [github.com/chrisdebian/morow](https://github.com/chrisdebian/morow). New versions are published there, and the About box and the privacy notice link now point there.
- The new-version check first asks `updates.2e0fru.uk` where releases are published, so a future move needs no app update. If that address can't be reached, it uses the last answer it saved, then GitHub.

## [0.8.28] - 2026-12-02

### Added

- Import a past walk from a GPX file made by another app: tap the import button at the top of Activity history, choose the file, check the preview (route, date, distance, time) and pick the activity. Files with no times (MapMyWalk, for example) are welcome: MOROW asks when you walked it and labels the walk "Imported, date entered by you". Imported walks mark the paths you walked, as recorded walks do, but are never uploaded to OpenStreetMap. The same file can't be imported twice, nor a walk that overlaps one already in MOROW. If there's no signal when you import, the walk is still saved but its paths aren't marked.

### Fixed

- Server: a path's "last walked" date now comes from the walk itself, not from when the walk reached MOROW's server. A walk sent days later (no signal) or an old imported walk no longer makes a path look walked today.

## [0.8.27] - 2026-11-17

### Added

- Deleting a walk that was uploaded to OpenStreetMap now offers "Also remove it from OpenStreetMap". It starts unticked; if you tick it, MOROW deletes the trace from your OSM account too. If that fails (no signal, say), the walk is still deleted from MOROW and a message tells you to remove the trace on the OSM website.
- Server: an empty table for MOROW's own copy of the paths shown on the map, so that later the map won't depend on the busy public Overpass servers. Nothing changes in the app yet.
- Server: once that copy is loaded, paths in Great Britain come from it instead of the public Overpass servers, so the map should stop showing "Couldn't load path data" when those servers are busy. An area with no paths now shows as empty rather than as an error. Outside Great Britain nothing changes.

## [0.8.26] - 2026-11-10

### Fixed

- Deleting a walk now takes its paths off your map and removes it from MOROW's server, along with the points it earned. A path stays marked if another walk also covered it. Walks recorded before this update can't unmark their paths on your phone. Their OpenStreetMap traces are not changed.
- MOROW no longer tells you about an update before its download is ready. If a new release is still being published, or its file failed to upload, the app now offers the newest release you can actually download.

## [0.8.25] - 2026-10-31

### Fixed

- A drive or walk could occasionally be uploaded to OpenStreetMap twice when you stopped recording and then came back to the app a second or two later. MOROW now remembers which recordings have already been uploaded, so it no longer sends the same one again.
- "Couldn't load path data" should appear much less often. MOROW's server now reuses map data it has recently fetched for nearby spots, keeps it for up to a week, and remembers it across restarts, so it can still show paths when the public OpenStreetMap data servers are overloaded.

## [0.8.24] - 2026-10-24

### Added

- The "Download an area" list now shows roughly how big each download is (for example "about 7.9 MB") before you start it, and explains at the top what a download is for: it saves the council's rights of way records on your phone so the council data gaps layer works without a signal. If the size isn't known yet, the list says "size unknown".

### Fixed

- Path data loads more reliably when the main public OpenStreetMap data server is overloaded. MOROW's server now tries a second public server, keeps every attempt within the time the connection allows, and, if both servers fail, shows the paths it last fetched for that area (up to a day old) instead of "Couldn't load path data".

## [0.8.23] - 2026-10-17

### Added

- MOROW now tells you when a newer version is available. On start-up it checks Codeberg for the latest release and, if it is newer than the installed version, shows a banner at the top of the map. Tap it to open the release page and download the APK, or dismiss it until the next launch.

## [0.8.22] - 2026-10-17

### Fixed

- Downloaded council areas are now actually used by the map. Inside a downloaded area, the council data layer reads the saved paths instead of fetching them, so it works without a signal. Previously a download was saved but never shown.
- After downloading a council area, the message now says it is saved for offline use and points to the council data gaps layer, instead of just "downloaded".

### Security

- Backend: sign-in tokens are now handled by PyJWT instead of python-jose, which had two unfixed security advisories (CVE-2026-85394 and, through its `ecdsa` dependency, PYSEC-2026-1325). Neither could be exploited in MOROW, but CI no longer needs to ignore them. Existing sign-ins stay valid.

## [0.8.21] - 2026-10-10

### Fixed
- **Community stats: "Total walks" renamed "Total activities"** — the number has always counted every recorded activity (walks, rides, cycles and so on), not only walks, as the "By activity" breakdown below it shows. The walking icon is replaced with a general route icon to match.

## [0.8.20] - 2026-09-22

### Added
- **Backend: region-download groundwork, now live in production** — `council_ways` rows carry a real `source_updated_at` date (parsed from Rowmaps' own attribution text; 145 of the 150 already-live authorities backfilled from data already in the database, no re-fetch needed — the remaining 5 were ingested by bespoke pre-Rowmaps scripts with council-specific attribution wording that doesn't carry a parseable date, and correctly report `null`), plus two new endpoints: `GET /api/v1/council-ways/authorities` (a lightweight picker-list summary — count, freshness date, and centroid per authority) and `GET /api/v1/council-ways/by-authority` (the actual per-authority download).
- **Download an area for offline use** — a new "Download an area" entry in the map's overflow menu opens a searchable, proximity-sorted list of every authority with PRoW data available, showing path count and a "Data last updated" caption. Tapping an authority downloads its full council data and stores it on-device; a downloaded authority shows a delete button instead, to remove it again. Data is cached in its own local database, independent of the existing walk-history one. Doesn't yet feed into the live map itself — that's a following step, not part of this change.

### Fixed
- **Backend now retries a failed Overpass request once, and caches a successful response for 15 minutes** — reduces how often the "Couldn't load path data" retry banner appears, by absorbing Overpass's own transient blips server-side instead of surfacing every one to the user.
- **Production disk-full incident (2026-09-21), root cause fixed**: the server's `max_wal_size` (1GB) was too large for its 4.8G disk, so Postgres routinely held ~830M of WAL — this tipped the disk to 100% full during the `source_updated_at` backfill, crashing Postgres and taking down every `council_ways` endpoint (including the pre-existing bbox one) until resolved. Fixed by lowering `max_wal_size` to 256MB and clearing the stale apt package cache; backfill then completed cleanly. Follow-up not yet done: the server is still running an older kernel than the one installed, and free disk headroom (~400M) is workable but not generous long-term.

## [0.8.19] - 2026-09-20

### Added
- **Upload diagnostics now record which trigger started each attempt** (cold start, app resumed, drive stopped, or manual retry) — so a future duplicate-upload recurrence is self-diagnosing straight from the on-device diagnostics screen, without needing a live `adb logcat` capture.

## [0.8.18] - 2026-09-18

### Added
- **Upload diagnostics screen** (map menu → "Upload diagnostics") — shows the rolling upload-timing log recorded on every OSM trace upload attempt, most recent first (walk, timestamp, outcome, duration). Added to read this data back off a real device without needing a debug/rooted build — the previous extraction method (`run-as`) doesn't work on the release build most people actually run day to day.

### Fixed
- **A walk could still be uploaded to OSM twice** — on a genuine cold start, Android's normal activity lifecycle fires a "resumed" event shortly after launch regardless of whether the app is actually returning from the background, so the automatic pending-upload retry scan could run twice in quick succession. If both scans took their snapshot of pending walks before either one's upload had written back, the same walk could get uploaded a second time once the first scan had already finished. The retry scan is now guarded against running twice at once.

## [0.8.17] - 2026-09-15

### Fixed
- The v0.8.16 release APK was built without the production backend URL baked in, so on a real phone it tried to reach the Android emulator's local-loopback address instead of `morow.2e0fru.uk` — every path-data and council-data fetch failed silently (no retry banner, no data). Rebuilt with `--dart-define=MOROW_API_BASE_URL=https://morow.2e0fru.uk` and confirmed the correct URL is compiled into the binary before releasing.

## [0.8.16] - 2026-09-15

### Fixed
- The v0.8.15 release APK asset was built from a stale checkout that had the app bar and Overpass-proxy fixes but not the version bump — it correctly ran the fixed code but reported itself as "0.8.14" in Settings. This release re-builds and re-verifies the same v0.8.15 code with the correct version embedded; no functional change from v0.8.15.

## [0.8.15] - 2026-09-14

### Added
- Backend: fourth council ingestion script (West Berkshire) — `scripts/ingest_west_berkshire.py`, same static-shapefile shape as Shropshire/North Somerset (no live feature service offered). Reprojects British National Grid to WGS84 locally via `pyproj`. Validated end-to-end against the real 3,060-record file: zero skipped, zero `source_id` collisions, designation counts match the council's own provenance record exactly. **Not yet run against any database** — same "must be run manually" state as every other council's script, and this council isn't wired into the app UI either.
- Backend: fifth council ingestion script (Enfield) — `scripts/ingest_enfield.py`, a genuinely different shape from every prior council: the source is MapInfo TAB format (not a shapefile) split into three separate layers (footpaths/bridleways/boats), read via `ogr2ogr` since `pyshp` can't parse TAB files, with designation determined by which layer a feature is in rather than a field value. Handles two real, previously-unencountered data-quality gaps: 10 of 338 footpath records have no per-segment id at all (falls back to a synthetic one), and one genuine pair of records shares an id despite covering different geometry (a new dedup pass added to guard against it). Validated end-to-end against the real 346-record file: zero skipped, all IDs unique after dedup, designation counts match the council's own provenance record exactly. **Not yet run against any database.**
- Backend: generic Rowmaps ingestion pipeline (`scripts/ingest_rowmaps.py`) — one parameterised script covering any of the 144 open-licence UK PRoW authorities Rowmaps (rowmaps.com) republishes in a uniform format, replacing the need for a bespoke script per council. Swindon is the first authority live via this pipeline (683 ways, in production).

### Fixed
- Council data gap layer, community stats, activity history, and settings were pushed behind the app bar's other icons on narrow phones, shrinking the MOROW title down to "M…". Only the two most-used toggles (map legend, council data gap layer) now sit directly in the app bar; everything else moved behind a "More" menu so the title always shows in full.
- The map's core rights-of-way data was queried directly from the public Overpass API on every map pan, causing regular "Couldn't load path data" failures. Moved server-side — the backend now proxies the same query (`GET /api/v1/prow-ways`), so the phone talks to MOROW's own backend instead of a shared, rate-limited third-party service directly.

## [0.8.14] - 2026-09-13

### Added
- YOU NOW SEE A "WHAT'S CHANGED" SUMMARY THE FIRST TIME YOU OPEN THE APP AFTER AN UPDATE — a short sheet highlighting what's new, instead of having to dig through the project's own changelog. Also reachable any time from Settings via a new "Changelog" row.

## [0.8.13] - 2026-09-04

### Added
- YOU CAN NOW DELETE A WALK FROM YOUR ACTIVITY HISTORY — swipe a walk left in the Activity history list and confirm to remove it. If it was already uploaded to OpenStreetMap, the trace stays there; this only removes the local record. Fixes the gap where an accidental recording (pocket-press, wrong button) had no way to be cleaned up.

## [0.8.12] - 2026-09-02

### Added
- THE COUNCIL DATA GAP LAYER IS NOW SWITCHED ON — this map overlay (already built) highlights nearby paths that are recorded in a council's own official Rights of Way register but missing from OpenStreetMap, using council data that's confirmed to be openly licensed. It was held back pending Wiltshire Council's own written confirmation that its data feed is genuinely open — that confirmation has now arrived, so the layer is live for Wiltshire.

## [0.8.11] - 2026-08-30

### Added
- TAPPING A WALK IN ACTIVITY HISTORY NOW SHOWS ITS RECORDED ROUTE ON A MAP, INSTEAD OF ONLY EVER BEING VIEWABLE LIVE WHILE RECORDING — opens a read-only map view of that walk's trace with start/end markers, using the GPS points already saved locally.
- SETTINGS NOW HAS AN OPENSTREETMAP ACCOUNT SECTION WITH A LOG OUT OPTION — previously there was no way to sign out and switch to a different OSM account on a shared device. Confirms before logging out; your walk history stays on the device either way, so a different person can sign in with their own account.

## [0.8.10] - 2026-08-22

### Fixed
- THE START/STOP RECORDING BUTTON ALWAYS SHOWED A WALKING-PERSON ICON, EVEN WHEN CYCLING, HORSE RIDING, OR DRIVING — the icon is now taken from the currently selected activity type, matching the icon already used to represent each activity elsewhere in the app (in the activity picker itself). The Stop icon while actively recording is unchanged.

## [0.8.9] - 2026-08-21

### Fixed
- WALK HISTORY COULD HANG INDEFINITELY DURING A BACKUP RESTORE — the app opens three separate database connections to the same local file (one each for the main map screen, app-lifetime backup writes, and the Settings screen's backup/restore actions), and a stale configuration meant for test isolation let them collide, sometimes locking each other out entirely. Fixed so all three now safely share one connection, matching how the underlying database is supposed to be accessed.

## [0.8.8] - 2026-08-21

### Fixed
- THE "COULDN'T LOAD PATH DATA" PROMPT COULD TIME OUT UNSEEN, LEAVING NO SIGN ANYTHING WAS WRONG — a failed fetch showed a SnackBar that auto-dismissed after 8 seconds regardless of whether the user saw it, after which the map showed no PRoW highlights with nothing on screen to explain why. Replaced with a persistent `MaterialBanner` that stays visible until a subsequent fetch for the current area actually succeeds, not on a fixed timer. Retry and Dismiss behave as before.

## [0.8.7] - 2026-08-18

### Fixed
- A RECORDING COULD BE CUT SHORT BY AN ORDINARY SCREEN LOCK/UNLOCK, WITH NO PROCESS DEATH INVOLVED — found 2026-08-14 after a real drive was split into 4 separate short recordings with "ended unexpectedly" messages, despite the app never actually crashing. The orphan-recovery check that runs on every app resume (not just app launch) was treating the walk currently being recorded in that same session as if it belonged to a dead previous session, force-finishing it and — since its upload status was still "pending" regardless — immediately uploading the truncated trace to OpenStreetMap. Both the recovery check and the upload retry now leave the walk that's actually still being recorded alone. FIELD-CHECKED 2026-08-15 — 6 real journeys, diagnostic log shows no duplicate-upload recurrence (doesn't yet cover the specific mid-drive-unlock trigger).

## [0.8.6] - 2026-08-13

### Added
- UPLOAD DIAGNOSTICS ARE NOW RECORDED DURABLY, NOT JUST TO LOGCAT — each OSM trace upload's outcome and duration are now saved to a rolling log of the last 20 uploads, surviving Android's log-buffer rotation, which had made it impossible to inspect exactly what happened during a fourth duplicate-upload recurrence found 2026-08-12. An unusually long duration on a successful upload is the signal to watch for, pointing at a possible transport-layer retry inside the underlying HTTP client rather than the app's own upload logic. FIELD-CONFIRMED 2026-08-13 — a real drive uploaded exactly once, verified directly against the on-device database (unique trace ID, no duplicates anywhere in walk history).

### Changed
- WEST BERKSHIRE'S COUNCIL DATA LICENSING PAGE ENTRY NOW SHOWS REAL ATTRIBUTION AND CAVEAT TEXT, NOT JUST A GENERIC "AVAILABLE UNDER AN OPEN LICENCE" NOTE — confirmed directly by the council (Stuart Higgins, Definitive Map Officer) on 2026-08-12, OGL v3.

## [0.8.5] - 2026-08-11

### Fixed
- A WALK COULD STILL BE UPLOADED TO OSM TWICE, A THIRD TIME, EVEN AFTER THE 2026-08-10 FIX — a real recurrence found 2026-08-11, on the very next drive after that fix was installed, with no process kill involved this time (confirmed via `dumpsys activity exit-info` — nothing in the window). The upload lock (`UploadCoordinator`) was created inside `MapScreen`'s own state, so it only protected against races within that one screen instance's lifetime — if the screen was ever recreated without the whole app process dying, the new instance got an empty lock with no memory of an upload already in flight under the old one, and both could succeed independently. The lock now lives at the app root instead, alongside the other app-lifetime singletons, so it survives regardless of how many times the map screen itself gets rebuilt during one running session.
- A WALK COULD STILL BE UPLOADED TO OSM TWICE, EVEN AFTER THE 2026-08-07 FIX — a real recurrence found 2026-08-10 (field evidence: five walks recorded, five expected upload emails, but one walk's confirmation arrived twice in the same minute, with no sign of it in the app itself). Root cause: the app wrote a walk's status to `uploading` before calling OSM's API and only to `uploaded` after — if the app died in the gap between OSM accepting the trace and that final write landing, the walk was left showing `uploading` with no way to tell it had, in fact, already succeeded, so the next automatic retry uploaded it again. The OSM trace ID returned on a successful upload (previously discarded) is now captured and stored — proof a walk was genuinely accepted, independent of whether the status write after it completed. A walk found stuck at `uploading` with a stored trace ID is now recognised as already done and never re-uploaded.
- OSM TRACES WERE ALWAYS DESCRIBED AS "MOROW WALK" EVEN WHEN RECORDED AS A DRIVE — the trace description sent to OpenStreetMap on upload hardcoded "walk" regardless of the recording's actual activity type. The OSM tags themselves were always correct (e.g. `morow,fourByFour`), but the human-readable description text wasn't. Now uses the activity's own recording verb (walk/cycle/ride/drive), matching the tags.
- THE "CONTRIBUTES TO OPENSTREETMAP" NOTICE ALWAYS SAID "WALK" TOO — same issue as above but in the one-time licence notice shown after your first upload. Now uses the activity's own recording verb, e.g. "Your drive contributes to OpenStreetMap".
- DISMISSING THE "COULDN'T LOAD PATH DATA" MESSAGE DIDN'T STOP IT COMING BACK — tapping the X only closed that one instance; moving another ~1km with the underlying fetch still failing (easily every minute or so while driving) brought the identical message straight back, making the dismiss button feel broken. It now stays dismissed for a couple of minutes, or until a fetch actually succeeds again.

## [0.8.4] - 2026-08-07

### Fixed
- A WALK COULD BE LOST ENTIRELY MID-RECORDING WITH NO TRACE — track points were held only in memory for the whole walk and written to the database in a single bulk save once the user tapped Stop. If the app process was killed at any point before that (confirmed via `dumpsys activity exit-info` on a real 50-minute field test: Android killed the process for `LOW_MEMORY` mid-walk), every point recorded so far was lost with nothing saved. Points are now persisted incrementally as each GPS fix arrives, so at most the points since the last fix are lost. An interrupted walk found on the next app launch is automatically recovered (finished using its last recorded point) and picked up by the existing pending-upload retry, rather than being stuck "in progress" forever or silently discarded. FIELD-CONFIRMED 2026-08-06/07 — a real ~121km field test showed no data loss, all points persisted correctly.
- SOME WALKS COULD BE UPLOADED TO OSM TWICE — the automatic on-resume retry and the manual retry-tap in Activity History had no shared lock, so a walk's upload could be triggered from both at once and submitted to OSM twice, with no visible sign of it in the app itself. Both paths now share an upload coordinator that prevents the same walk being uploaded concurrently. FIELD-TEST BUG, found and fixed 2026-08-07, following a real ~121km field test.
- A WALK COULD BE STUCK SHOWING "UPLOADING" FOREVER — if the app process was killed again while an upload was genuinely in flight, nothing ever retried it on a later launch, since the automatic retry only checked for pending/failed status. Now retried on the next resume too, safely, using the same coordinator as the fix above.
- THE ACTIVITY HISTORY SCREEN SILENTLY ENDED YOUR RECORDING WITHOUT TELLING YOU — if the app process was killed mid-recording, the next launch correctly recovered and saved what had been captured (no data loss), but did so with no message, leaving you unaware your walk had ended and a new one needed starting manually. Now shows a message when this happens.

### Changed
- Renamed the "Walk history" screen to "Activity history", since the same list already shows both walks and drives together — the old title was misleading for anything that wasn't a walk.

## [0.8.3] - 2026-08-03

### Fixed
- WALK RECORDING COULD SILENTLY NEVER TRACK A SINGLE GPS POINT — `enableWakeLock: true` on the recording position stream requires the `WAKE_LOCK` manifest permission, which was never declared. Without it, acquiring the wake lock threw a `SecurityException` that killed the entire position-update event channel before it ever opened, so the blue dot never moved and the walk was saved as zero length, with no visible error. Confirmed on-device via logcat and fixed by adding the missing permission. FIELD-CONFIRMED 2026-08-03 — a real walk showed better location refresh and the track was captured and uploaded successfully.

## [0.8.2] - 2026-07-30

### Fixed
- Council data screen no longer shows Nottinghamshire as an open-licence PRoW data source — the council's own team confirmed their data is derived from Ordnance Survey products and is not available for reuse under OGL, contradicting a third-party listing this had been sourced from

## [0.8.1] - 2026-07-28

### Fixed

- **Live tracking could freeze mid-walk with no recovery** — the GPS position stream was subscribed with no `onError` handler and no staleness detection, so if the underlying Android location stream silently stopped emitting (a known `geolocator` behaviour around some power-saving/location-provider transitions), the app never noticed: distance stayed frozen, the trail stopped growing, and the position dot never recovered even well after the walk ended. Stream errors are now logged instead of silently swallowed, and a watchdog detects 30+ seconds of silence during an active recording, automatically re-subscribes, and shows a "GPS signal lost — trying to reconnect..." message. Code-complete and unit-tested; awaiting the next field walk to confirm it resolves the freeze seen on 2026-07-23.

### Added

- **Walked-ways record is now offline-durable and included in the local backup** — which OSM ways a user has confirmed as walked was previously only known via a live network call to MOROW's backend (`fetchWalkedWayIds`), with no local persistence at all: a user with no signal saw a blank overlay until connectivity returned, and a fresh install had nothing to show until the network round-trip succeeded. Walked ways are now recorded locally the moment a walk uploads (regardless of whether the backend submission itself succeeds), the map screen seeds its "already walked" overlay from this local record before any network fetch completes, and the SAF backup file now includes it alongside walk history — so it survives a phone change or reinstall the same way walk history already did. Backup schema bumped to 2; older schema-1 backups still restore cleanly (walked ways just default to empty for those).

### Fixed

- **OSM sign-in never returned to the app on devices where Firefox is the default browser** — `FlutterWebAuth2.authenticate()` had no `customTabsPackageOrder` set, so it opened whatever the OS default browser was; on Firefox the OAuth callback never handed control back to MOROW. Set an explicit browser preference order favouring Chrome/Edge (same fix already shipped in PillarPoint's T:UK sign-in).
- **Live location dot lagging behind actual position during a walk** — Android's fused location provider was defaulting to one update per 5 seconds (`AndroidSettings.intervalDuration`'s unset default), since the app used the generic `LocationSettings` class which has no way to override it. Switched to `AndroidSettings` with a 1-second interval and a 2 m distance filter.
- **Recording could be silently killed mid-walk by Android's background execution limits, losing the whole in-progress trace** — no foreground service was declared anywhere, and recorded points only ever existed in memory until the walk was stopped normally. Walk recording now runs as a proper Android foreground service (via `geolocator`'s built-in `foregroundNotificationConfig`) with a persistent notification, so the app is no longer eligible to be killed by the OS while backgrounded during an active recording.
- **An accidental start/stop tap created a permanent junk walk entry** — walks were saved and upload-attempted unconditionally, with no minimum threshold, so a walk stopped within a second of starting (covering effectively no distance) showed up in Walk history as a real entry, permanently flagged with a "failed to upload" icon for a trace that was never meant to exist. Walks under both 5 seconds and 10 metres are now discarded silently instead of saved.
- **The upload-retry affordance on Walk history was real but undiscoverable** — the failed/pending upload icon was already tappable and worked, but had no visible label, only a `Tooltip` that needed a long-press to reveal on Android, and gave no feedback while a retry was actually in progress. Added a visible "Tap to retry" label next to the icon and a spinner + "Retrying…" state while the retry is in flight; a second tap while one is already running is now ignored instead of starting a concurrent upload.

## [0.8.0] - 2026-07-14

### Added

- **Local backup folder for walk history** — Settings now offers "Set up"/"Change" for a user-picked local folder (Android Storage Access Framework) that MOROW writes a full walk-history snapshot to whenever the app is backgrounded. On a cold start, if a folder grant exists but the local walk database is unexpectedly empty, MOROW silently checks that folder and offers to restore from it. A SAF permission grant does not survive an app uninstall even though the backup file itself does, so after a reinstall the automatic check has nothing to work from — Settings also offers a manual "Restore from a folder" action (re-picks the folder fresh) as the real recovery path for that case. Restoring skips any walk whose id already exists locally, so it is safe to run more than once.
- **Council data gap layer (built, not yet enabled)** — an optional, toggleable map layer highlighting rights of way recorded in a council's own official open Definitive Map data with no matching, correctly-tagged way in OpenStreetMap yet (the same pattern found in the CHIP108 case that started this whole line of work). A one-time explainer dialog on first use makes clear this reflects data availability, not a fault in the path or the app. Built against the Wiltshire vertical slice shipped in v0.7.0. **Currently disabled behind a kill-switch** pending a formal licence confirmation from Wiltshire Council — see `MapScreen.councilGapLayerEnabled` in `lib/map/map_screen.dart`.

### Changed

- **Consent screen now explains why a journey matters, not just the privacy mechanics** — added a "Why your journey matters" section ahead of the existing "Your data and privacy" section, explaining that an inaccurately-mapped right of way risks looking unmapped or being harder to defend, and that a journey's uploaded GPS trace becomes real evidence keeping it correctly mapped for everyone, not just MOROW users. Deliberately activity-neutral wording throughout (this screen shows before activity type is chosen, and originally used walker-only language - "your walk" - caught and fixed same day).

### Fixed

- **"Couldn't load path data" message had no visible way to dismiss it, and could feel like it never went away** — the error snackbar only offered a "Retry" action, relying on an undiscoverable swipe-to-dismiss gesture; it also fired again on every map pan while the underlying fetch kept failing, effectively re-queuing itself. Added an explicit "Dismiss" button, and the message no longer stacks a new snackbar while one from the same failure is still showing.

## [0.7.0] - 2026-07-13

### Added

- **Council data licensing page** — a new screen (accessible from the map's app bar) showing which UK councils have released their Rights of Way data under an OSM-compatible open licence. Explains why some areas of the map may show less detail than others (not because MOROW failed to find paths, but because the council hasn't published its data openly yet), and credits councils that have. Sourced from a periodically-updated bundled dataset covering all 161 England & Wales Rights of Way authorities.
- **Backend: council data vertical slice (Wiltshire only)** — new `council_ways` table, `GET /api/v1/council-ways` endpoint (bbox-filtered, no auth required — public licensed data), and an ingestion script (`scripts/ingest_wiltshire.py`) that pulls Wiltshire Council's official ArcGIS Open Data Hub feed under OGL. Proof-of-concept groundwork for the map augmentation layer, not yet exposed anywhere in the app UI. Verified end-to-end against a real local Postgres before this touched production — caught and fixed a real data-loss bug in the process (a duplicate-reference-different-designation case silently dropped one segment; now keyed on the source's own stable feature ID instead). **Note:** the migration applies automatically on next deploy (`deploy.sh` runs `alembic upgrade head`); the ingestion script itself must still be run manually — nothing populates `council_ways` automatically yet.
- **Backend: second council ingestion script (Shropshire)** — `scripts/ingest_shropshire.py`, a genuinely different ingestion shape from Wiltshire, not a copy with the URL swapped: Shropshire has no live feature service yet (only a WMS is planned, which wouldn't serve queryable geometry anyway), so this reads a static shapefile emailed directly by the council instead of pulling from an API. Reprojects British National Grid to WGS84 locally via `pyproj` (Wiltshire's ArcGIS server did this server-side). Validated end-to-end against the real 14,053-record file: zero skipped, zero `source_id` collisions, coordinates land correctly within Shropshire's real geographic bounds after reprojection. **Not yet run against any database** — same "must be run manually" state as Wiltshire's script, and this council isn't wired into the app UI either.

### Security

- **Backend dependencies bumped to clear real CVEs** — `starlette` (via `fastapi` 0.115→0.139) fixed a `Host`-header path-confusion bug that could bypass path-based auth checks, plus two request-smuggling/DoS-class issues; `pytest` bumped to 9.0.3 for a local-tmp-dir DoS fix; `cryptography`/`pydantic-settings` patch-bumped. One CVE (`ecdsa`, Minerva timing side-channel, no fix available upstream) is documented and explicitly ignored in CI — MOROW's JWTs use HS256, not ECDSA, so the affected code path is never exercised.

### Fixed

- **Requests with no bearer token now correctly return 401 instead of 403** — a side effect of the `fastapi`/`starlette` security bump above (`HTTPBearer`'s missing-credentials status code was a long-standing upstream inconsistency). The Flutter client already checked specifically for 401 to trigger re-authentication, so the old backend behaviour was quietly mismatched with what the app expected; this corrects it rather than changing established behaviour.
- **Completed walks never told MOROW's own backend which paths were covered, so the "needs survey" halo could never clear** — `_saveAndUpload` only wrote locally and uploaded a raw GPX trace to OpenStreetMap, which has no connection to MOROW's own way-tracking data; `POST /api/v1/walks` was never called by anything in the app. Added a `WayMatcher` that matches a completed walk's GPS trace against nearby confirmed PRoW ways and submits the result to the backend after a successful OSM upload; the "needs survey" halo now updates immediately on a successful submission rather than only at the next app start. Walked-way data is also now re-fetched whenever nearby path data re-fetches while panning, not just once at startup.

## [0.6.0] - 2026-07-11

### Added

- **App version now shown in Settings** — Chris noticed there was no way to check which version was installed. Added a "Version" entry to the bottom of the Settings screen (via `package_info_plus`).

### Fixed

- **A failed map data fetch showed no error and could silently wipe out paths already on screen** — `ProwService.fetchNearby()` swallowed both network errors and non-200 responses from OpenStreetMap's Overpass service, returning an empty list either way; `MapScreen` couldn't tell "genuinely no paths here" from "the fetch failed," so a single transient failure (Overpass being temporarily busy, which does happen) cleared any paths that were already showing, with nothing on screen to explain why. `fetchNearby()` now returns `null` specifically on failure; `MapScreen` keeps showing whatever was last successfully loaded and shows a "Couldn't load path data — OpenStreetMap's map service may be busy" message with a Retry button, on both the first load and any refetch while panning.

## [0.5.0] - 2026-07-08

### Added

- **Walk-upload retry on app resume, plus manual retry** — a walk that finished with no signal (the normal case in the field, not the edge case) previously only retried its upload once, at the next cold app start; if local data was lost before then (uninstall, device loss, user error) the walk never reached OSM or MOROW's backend at all, and wasn't recoverable from either. `MapScreen` now retries automatically whenever the app returns to the foreground, and the "not yet uploaded" icon on any walk in Walk history can be tapped to retry that walk immediately. Doesn't yet cover retry-on-reconnect while the app stays backgrounded, or a persistent "N walks pending" indicator — see roadmap.

### Fixed

- **Installing a new release repeatedly wiped all local walk history and GPX tracks** — MOROW had no dedicated release keystore, so release builds were signed with whatever debug keystore happened to be on the machine that built them. Android's debug keystore is auto-generated per machine and was never shared, so a laptop-built APK and a CI-built APK carried different certificates — installing a build with a different certificate than what's on the device can't be treated as a normal update, so Android silently wipes local data instead. Added a dedicated release keystore (same pattern as TrailDigi); CI decodes it from a secret for release builds only, and deletes it afterwards. One-time cost: the very next install after this fix still wiped data (old cert to new cert), but every release after that shares the same certificate and updates normally.
- **A debug build could still wipe release data (and vice versa) even after the keystore fix** — the keystore fix only covers release-to-release installs; a debug build still falls back to debug signing, a different certificate. Debug builds now get their own `applicationId` suffix (`.debug`) and a distinguishing "MOROW Debug" label, so a debug install is a fully separate app from a release install and can never collide with its data, regardless of signing.

## [0.4.0] - 2026-07-04

### Fixed

- **Overpass silently rejected every request from the app with HTTP 406, while curl/browser requests to the identical endpoint succeeded** — the Dart `http` package sends no `User-Agent` by default, unlike curl; Overpass (like the wider OSM ecosystem) expects API clients to self-identify. `ProwService.fetchNearby` failed silently on every call as a result (see the "silent failure" fix above), masking the `footway` bug below behind what looked like a data problem. Added a descriptive `User-Agent` and explicit `Content-Type: application/x-www-form-urlencoded` header to the Overpass POST request. Confirmed fixed on-device 2026-07-03: the known CORM117 path (and 20 other confirmed PRoW ways) now render correctly.
- **`ProwService.fetchNearby` failed completely silently on any network error or non-200 response** — no logging, no on-screen indication, indistinguishable from "genuinely no paths nearby." Directly caused the confusion diagnosing the two bugs above. Added `debugPrint` logging of the failure reason and the Overpass response/element counts.
- **Confirmed PRoW paths tagged `highway=footway` were invisible on the map, regardless of GPS position or distance** — the Overpass query's highway-type filter only recognised `footpath`, `bridleway`, and `cycleway`, but `footway` is the OSM-standard tag for a paved pedestrian path (`footpath` is a rare, non-standard synonym). Confirmed via Overpass on 2026-07-03, sampling a real area: 10/10 `prow_ref`-tagged ways were `footway`, zero were `footpath`. Found while investigating a field report of a known `prow_ref`-tagged path (CORM117, `highway=footway`) showing no change after the Tier 2 candidate-detection update. Added `footway` to the query's highway-type filter and to `ProwDesignation.fromHighwayValue`, and dropped the highway-type restriction on the `prow_ref` clause entirely (a `prow_ref` tag is confirmed PRoW regardless of highway subtype, same as the `designation=` clauses already work). Likely explains a meaningful share of "no paths near me" cases beyond the specific Tier 2 gap it was found investigating.
- **Back press during OSM sign-in could exit the app entirely, silently completing the login in the background** — confirmed via logcat on 2026-07-03: when the Android/Firefox Custom Tab handed control back to MOROW right as a Back press landed, there was no in-app route to pop, so Android sent the whole app to the home screen instead. The token exchange had actually already succeeded by that point, but the user had no way of knowing — reopening the app was the only way to discover sign-in had worked. `LoginScreen` now wraps itself in a `PopScope` that intercepts Back while sign-in is in progress and shows a "Signing in, please wait…" message instead of letting the app close. Note: this does not cover every variant of the underlying upstream `flutter_web_auth_2` issue — see Technical Debt.
- **OSM sign-in failing with "unknown client"** — `OsmAuthService.clientId` was still the unreplaced placeholder from scaffolding, so OSM's OAuth2 server rejected every login attempt. Wired in the real Client ID from the registered "MOROW" OSM OAuth2 application.
- **OSM sign-in then failing token exchange with HTTP 401** — the registered "MOROW" OSM OAuth2 application was set to "Confidential", which requires a client secret; MOROW's PKCE flow deliberately sends no secret (public/native client). Fixed by unticking "Confidential Application" on the OSM application settings — no code change needed.
- **App display name showing lowercase "morow"** on the Android launcher (`android:label`) and iOS (`CFBundleDisplayName`, `CFBundleName`) — corrected to "MOROW" per branding (all-capitals, exception: URL path components only).
- Added diagnostic logging (`debugPrint`) to the OSM sign-in failure path, and on-screen guidance explaining that the OpenStreetMap browser page may not close automatically (a known upstream `flutter_web_auth_2` issue on Android) and that tapping Back once is expected, not a sign of failure.
- **Community stats screen spinning forever instead of showing an error** — `CommunityStatsService.fetchStats` (and `MorowApiService`'s auth-exchange and walk-history calls) had no request timeout, so a slow or unreachable backend left the loading spinner running indefinitely rather than reaching the existing error state. Added a 10-second timeout to all three calls.
- **Walk-recording button had no label and used "walk" wording regardless of activity** — the map screen's floating action button had no tooltip at all, and its icon-only design meant a first-time user could tap it by accident with no explanation. Added a tooltip that reads "Start"/"Stop" plus a verb matching the user's chosen activity (walk/cycle/ride/drive), via a new `ActivityType.recordingVerb` getter.
- **No PRoW paths ever appeared on the map, for any user** — `MorowApiService.fetchWalkedWayIds` expected the backend's `GET /api/v1/ways/history` response to be a bare JSON array, but it actually returns `{"ways": [...]}` (plus the code read a `way_id` field that doesn't exist — the real field is `osm_way_id`). This threw uncaught inside a `Future.wait` pair alongside the Overpass fetch, so the whole combined operation failed silently and neither the walked-paths overlay nor the eligible-paths overlay ever rendered — for every user, every time, since day one. The existing unit test mocked the same wrong (bare-array) shape, so it never caught this. Fixed the parsing and the test mocks to match the real backend contract.
- **No way to recentre the map after panning away from your location** — added a small "Centre on my location" floating button above the recording button.
- **Recentre button gave no feedback and could return a wildly inaccurate location indoors** — tapping it showed nothing while waiting for a GPS fix, so a slow fix (or one that silently failed) looked like the button doing nothing. Confirmed on device: indoors, with no GPS satellite visibility, the fix fell back to WiFi-based positioning and moved the map ~8 miles from the actual location. Added a 15-second `timeLimit` to the location request (gives the fused provider a real chance at a GPS fix instead of returning the first, possibly inaccurate, result), a loading spinner on the button while a fix is in progress, and a SnackBar if the fix fails outright.
- **Unsurveyed paths didn't stand out on the map even once rendering was fixed** — the old design gave already-walked paths a green halo and left unsurveyed paths looking like any other line, the opposite of what's useful (you want the ones that still need a visit to catch your eye, not the ones you've already done). Unsurveyed eligible paths now get a bold amber halo instead.
- **Real footpaths near the user weren't appearing at all, even with the rendering fix above** — confirmed via field testing near Corsham: the Overpass query only matched ways with an explicit `designation=*` tag, but many genuine UK footpaths in OSM only carry the base `highway=footpath` tag, without that extra PRoW-legal-status tag. The query now also matches ways with a `prow_ref` (Definitive Map cross-reference) even without `designation` — treated as confirmed, since `prow_ref` alone is a solid legal signal — and bare `highway=footpath`/`bridleway`/`cycleway` ways with neither signal, rendered in a distinct muted grey and never given the amber "needs survey" halo, since MOROW has no evidence those are actually a right of way.
- **OSM attribution hidden behind the recentre/record buttons** — the map's OpenStreetMap attribution defaults to the bottom-right corner, which the recentre and record FABs (added earlier today) now also occupy; the attribution was being drawn underneath them. Moved to `AttributionAlignment.bottomLeft`, confirmed visible on device.
- **Debug-mode "BOTTOM OVERFLOWED BY 1.00 PIXELS" warning on every walk history tile** — the three-item trailing column (upload icon, duration, distance) was 1px taller than the space `ListTile` allowed it. Tightening `minVerticalPadding` had no effect (confirmed on-device — same overflow amount, so padding wasn't the actual constraint); wrapped the column in a `FittedBox(fit: BoxFit.scaleDown)` instead, which also protects against overflow at larger accessibility text-scale settings. Invisible in release builds, but a real layout bug spotted during field testing.

### Added

- **PRoW data re-fetches as the map moves, not just once at app launch** — previously `fetchNearby` only ran at startup, so panning to browse a different area, or walking far enough during a long recording, showed no paths at all once you left the original ~2km fetch radius, with no indication why. The map now re-fetches whenever it's moved more than 1km from where data was last fetched, debounced to 800ms of settled movement so continuous panning or walking doesn't fire a query per frame. Covers both triggers with one mechanism, since both a manual pan and the new auto-follow behaviour move the same map centre.
- **Map auto-follows live position while recording, with a closer default zoom** — default zoom raised from 13.0 (city-scale) to 16.0 (path-level detail), for all activity types, not just walking. While actively recording (walk, cycle, ride, or drive), the map now automatically re-centres on each new GPS fix, so you don't lose track of your position relative to nearby paths. A manual pan or zoom stops the auto-follow (you're deliberately looking around); tapping recentre, or starting a new recording, resumes it.
- **Map colour legend** — new legend icon in the map's app bar opens a bottom sheet explaining every colour and line style the map uses: the 5 designation colours (footpath, bridleway, byway, restricted byway, cycleway), the confirmed-but-unwalked amber halo, muted grey for unconfirmed ways, and dashed amber for Tier 2 candidates. Previously none of this was explained anywhere, a real first-impression problem now that real PRoW data actually renders on the map.
- **Current-position marker on the map** — previously the map only ever centred on the user once (or on recentre-tap) with nothing marking "you are here" on the map itself, reported as costing real time scrolling and zooming to relocate yourself. A small marker now shows your last known position, updating on initial load, recentre, and continuously while a walk is being recorded.
- **Settings screen** — reachable via a new settings icon in the map's app bar; lets you change activity type (Walker/Cyclist/Horse rider/4×4) after onboarding, which previously had no way to be changed at all despite the onboarding screen's own footer text claiming otherwise. Selecting a new type saves immediately with a confirmation SnackBar; the map reloads eligible-path filtering and the record button's verb without needing to relaunch the app. The activity-type picker UI is now shared between onboarding and Settings via a new `ActivityTypePicker` widget rather than duplicated.
- **Access disclaimer** — one-time notice shown on first map load, warning that a path shown on the map may not currently be open, legal, or passable; shorter persistent reminder added to the "About MOROW" dialog too.
- **Privacy notice link** — the first-run consent screen now has a tappable link to the full privacy notice, instead of showing its URL as unclickable text.
- **Candidate PRoW detection (Tier 2, first pass)** — bare `highway=footpath`/`bridleway`/`cycleway` ways with no `designation` tag now get flagged as an unconfirmed "candidate" (distinct dashed amber line) when a `fixme`/`note` tag mentions a right of way and there's no conflicting `access=private`/`access=no` tag. Still legally unconfirmed — never rendered the same as a confirmed PRoW — but a step up from the flat muted grey used for every other unconfirmed way.
- **GDPR right of access and right to erasure endpoints implemented** — `GET /api/v1/users/me` (profile + total points), `DELETE /api/v1/users/me` (deletes personal walk records, anonymises the user row), `GET /api/v1/users/me/export` (full JSON data export). Previously stubbed returning 501; 15 new/updated backend tests.
- **Phase 3 gamification specification** in `ARCHITECTURE.md` — rarity tier rules, path completion thresholds, anti-cheating checks, leaderboard opt-in privacy model, badge schema and v1 triggers, remoteness multiplier implementation plan.
- **Backend live at `https://morow.2e0fru.uk`** — Phase 2.6 deployment complete: Mythic Beasts VPS (Debian 12, UK), PostgreSQL 15, FastAPI + Alembic, nginx reverse proxy, Let's Encrypt TLS. Deploy script at `backend/deploy/server-setup.sh`. Health endpoint: `https://morow.2e0fru.uk/health`.
- **Community stats screen** — bar-chart icon in the map app bar opens a monthly stats view: total walks, total km, new paths first walked, and active users; breaks down km and users by activity type. Month navigation arrows let you browse history. `GET /api/v1/stats?period=YYYY-MM` backend endpoint implemented (no auth required; aggregate only); 7 pytest tests.
- **Walked-path overlay** — paths the user has previously walked now appear on the map with a green halo behind the designation-colour line. The app silently calls `GET /api/v1/ways/history` on launch (JWT cached in secure storage; graceful no-op if not logged in or backend unreachable).
- About dialog (info icon in app bar): shows full app name "Maintaining Our Rights of Way", tagline, one-line description, and Codeberg repo URL.
- Ramblers "Don't Lose Your Way" roadmap entries: Phase 6 contact plan (Jack Cornish, dlyw@ramblers.org.uk) with 5 specific objectives including publicity to 100k+ members; Parking Lot deep-integration ideas (DLYW path layer, evidence export, "missing path" flag, DLYW Pioneer bonus).
- Way status endpoint (`POST /api/v1/ways/status`): batch query returning walk_count, tier (`pioneer`/`rare`/`established`), and `walked_by_me` for each OSM way ID; unknown ways return pioneer defaults; response preserves input order; 11 pytest tests.
- Walk submission endpoint (`POST /api/v1/walks`): inserts walk row, upserts each way (incrementing `walk_count`), inserts `walk_ways` rows, computes and writes `points_events` — all in a single transaction. Returns a points breakdown per way. Tier scoring: 3× pioneer (first ever walk), 2× rare (1–4 prior walks), 1× established (5+). `WalkWayIn.designation` field added to schema. 15 pytest tests.
- Auth endpoint implemented (`POST /api/v1/auth/exchange`): verifies OSM OAuth 2.0 token, upserts user row, returns a signed MOROW JWT; 3 pytest tests (success, consent refused, invalid OSM token); CI now runs `pytest tests/ -v`.
- `get_current_user_id` FastAPI dependency: extracts and verifies MOROW JWT from `Authorization: Bearer` header; wired into all `/users/me` endpoints; 3 tests (missing token → 403, invalid → 401, valid → auth passes).
- Backend scaffold (`backend/` directory): FastAPI skeleton with all Phase 2 API endpoints stubbed (`/api/v1/auth/exchange`, `/api/v1/walks`, `/api/v1/ways/status`, `/api/v1/stats`, `/api/v1/users/me`), asyncpg connection pool, Pydantic request/response schemas, Alembic migrations for the full Phase 2 schema (`users`, `ways`, `walks`, `walk_ways`, `points_events`), `.env.example`, and a dedicated Forgejo Actions CI job.
- `dart pub audit` security audit step added to CI — runs on every push and PR.
- README: expanded "Non-Goals" into "What MOROW is not" — makes scope clear to contributors before they propose features.
- CONTRIBUTING.md: added "Suggesting ideas" section — directs contributors to check scope and roadmap before opening a feature request.

**Phase 1 — Scaffold**
- Flutter project with Forgejo Actions CI (lint, format, test, debug APK build).
- OSM tile rendering via `flutter_map` + OpenStreetMap tiles.
- Location permission handling — `LocationService` abstraction; map centres on
  user at zoom 13 when granted; permanent-denial banner with Settings shortcut.
- OSM OAuth 2.0 login flow (PKCE) with GDPR consent screen.
- First-run activity profile screen — Walker / Cyclist / Horse rider / 4×4;
  persisted to SharedPreferences; changeable in Settings; "Accessibility
  preferences — coming soon" stub shown.
- PRoW overlay filtered by activity type — Overpass API (2 km radius); five
  `designation` types; UK waymarker colours; silent-fail on network error.

**Phase 2 — Core Walk Logging**
- GPS trace recording — `WalkRecorder` accumulates `WalkPoint`s; live
  duration/distance banner in `MapScreen` while recording.
- Walk history — `SqliteWalkRepository` (sqflite); `walks` and `walk_points`
  tables; walks persisted on stop.
- GPX export — `walkToGpx()` generates GPX 1.1 with UTC-timestamped track
  points.
- OSM GPS trace upload — `OsmApiTraceUploader`; multipart POST to
  `api.openstreetmap.org/api/0.6/gpx/create`; Bearer token auth; visibility
  `trackable`; fire-and-forget on walk stop.
- Walk history screen — `WalkHistoryScreen`; history icon in `MapScreen`
  AppBar; colour/icon by activity type; formatted date, duration, and distance.
- OSM source tagging — `morow` tag included in every uploaded trace so
  contributions are attributable in OSM aggregate queries.
- ODbL data licence notice — one-time `AlertDialog` shown on first walk stop;
  informs user that GPS traces are uploaded under ODbL.
- Upload queue infrastructure — `UploadStatus` enum
  (`pending/uploading/uploaded/failed`) on `Walk`; `upload_status` column in
  SQLite (schema v2 with `onUpgrade` migration); `updateUploadStatus()` on
  `WalkRepository`.
- Upload status lifecycle — `MapScreen` sets status to `uploading` before
  upload and `uploaded`/`failed` after; retries `pending`/`failed` walks on
  app start.
- Base points system — `Scoring.basePoints()` awards 1 point per 100m walked
  on an eligible path; `Walk.score` stored in SQLite and displayed in walk
  history. Rarity multiplier (Pioneer/Rare/Established) deferred to backend.

### Changed

- Nothing yet.

### Fixed

- Nothing yet.

---

<!-- Releases will be added here as the project matures -->
