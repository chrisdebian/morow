# MOROW — Maintaining Our Rights of Way

![MOROW — Know the way. Respect the way.](img/hero.png)

[![CI](https://github.com/chrisdebian/morow/actions/workflows/ci.yml/badge.svg)](https://github.com/chrisdebian/morow/actions/workflows/ci.yml)
[![Licence: GPLv3](https://img.shields.io/badge/licence-GPLv3-blue)](LICENCE)
[![Flutter](https://img.shields.io/badge/Flutter-stable-02569B?logo=flutter&logoColor=white)](https://flutter.dev)
[![style: very good analysis](https://img.shields.io/badge/style-very_good_analysis-B22C89.svg)](https://pub.dev/packages/very_good_analysis)
[![Last commit](https://img.shields.io/github/last-commit/chrisdebian/morow)](https://github.com/chrisdebian/morow/commits/main)

> **Status:** Early development — Phase 2 complete; backend live at `https://morow.2e0fru.uk`. Beta APK available on the [releases page](https://github.com/chrisdebian/morow/releases).

## Screenshots

| Map with PRoW overlay | Walk in progress | Activity profile |
|---|---|---|
| ![Map showing PRoW overlay, with confirmed paths outlined in amber and a candidate way in dashed red](img/screenshot-map-overlay.png) | ![A walk recording in progress, showing the elapsed time and distance banner](img/screenshot-walk-recording.png) | ![The activity profile screen, showing Walker, Cyclist, Horse rider, and 4x4/Byway options](img/screenshot-activity-profile.png) |

---

MOROW is an open source, cross-platform mobile app that gamifies walking Public Rights of Way
(PRoW) across the UK. It encourages people to use lesser-walked footpaths — for health,
wellbeing, and path preservation — whilst contributing GPS traces and map quality data back
to [OpenStreetMap](https://www.openstreetmap.org/).

---

## Why MOROW?

Public footpaths across the UK are falling into disuse. Overgrown and overlooked, many risk
being lost entirely. MOROW gives walkers a reason to seek out the paths less travelled — earning
more points the rarer the walk — whilst quietly improving the map for everyone.

Every walk recorded in MOROW has the potential to:

- Preserve a footpath by establishing continued use
- Upload a GPS trace to OpenStreetMap
- Flag map quality issues for the OSM community to resolve
- Support the Ramblers [Don't Lose Your Way](https://www.ramblers.org.uk/get-involved/campaign-with-us/dont-lose-your-way-2026.aspx) campaign

---

## Features

### Working now

- OSM map with public footpaths highlighted, colour-coded by type (waymarker colours) and filtered by activity profile
- GPS trace recording and automatic upload to OpenStreetMap
- OSM OAuth 2.0 login (no separate account required)
- Activity profile on first run: Walker · Cyclist · Horse rider · 4×4/byway
- Walk history with upload status (queued / uploading / uploaded / failed)
- Base points system: 1 point per 100m walked on an eligible path

### Planned

- Rarity bonus points — Pioneer (3×), Rare (2×), Established (1×) — requires backend
- Map quality reporting (blocked paths, missing signs, tagging errors)
- Leaderboards (opt-in) and badges

---

## What MOROW is not

This section exists so that contributors can check their ideas against MOROW's scope before opening an issue.

- **Not a general-purpose navigation app.** MOROW does not provide turn-by-turn directions or A-to-B routing. It shows Public Rights of Way and records your trace — where you go is up to you.
- **Not an OSM editor.** MOROW does not let you edit OpenStreetMap directly. GPS trace uploads contribute evidence passively; a future phase will add StreetComplete-style prompted tasks for users who want to do more, but free-form map editing is out of scope.
- **Not a route planner (v1).** MOROW does not generate suggested routes. It shows you what PRoW is nearby — planning a walk is left to the user.
- **Not a replacement for OS Maps or the Definitive Map.** MOROW uses OpenStreetMap data only. It cannot guarantee that every path shown is currently open, passable, or accurately mapped. A path on the map is not a promise.
- **Scotland and Northern Ireland are not supported in v1.** PRoW frameworks in Scotland and Northern Ireland differ substantially from England and Wales. They are future geography, not a v1 target.
- **Non-walking users are not supported in v1 — but they are explicitly committed to.** Wheelchair users, cyclists, and horse riders are equal citizens in MOROW's vision. v1 serves walkers because scope must be managed, not because other users matter less. The codebase must not make adding them harder.

---

## Accessibility

Walkers are supported in v1. Wheelchair users, cyclists, horse riders, and other path users
are explicitly committed to on the roadmap — they are equal citizens in MOROW's vision,
not afterthoughts.

---

## Platforms

**Lead platform: Android.** The primary developer uses Android hardware; the project is built and tested on Android first.

**Recording with the screen locked (Android).** Android's default battery setting can pause GPS while the screen is locked, which leaves long straight lines in a walk. The first time you record, MOROW asks once whether it may keep recording; you can change this later in Settings → Recording with the screen locked. Some phone makers (Samsung, Xiaomi and others) add their own battery savers on top of Android's: if your walks still have gaps, see [Don't kill my app!](https://dontkillmyapp.com/) for your phone's steps.

**iOS: designed in from day one, open to community contributors.** MOROW is built with [Flutter](https://flutter.dev/), which compiles the same Dart codebase to both Android and iOS. An iOS developer with Apple hardware can add iOS support — certificates, signing, permissions, platform-specific testing — without rewriting any of the business logic, UI, or OSM integration.

**Why Flutter rather than a native Android app?** A Kotlin/Android-only codebase would require a complete iOS rewrite from any future contributor. Flutter shares everything — map rendering, GPS recording, gamification, OSM OAuth — across both platforms from a single codebase. An iOS contributor extends what already exists rather than starting from scratch.

Distribution via F-Droid (FOSS build) planned.

---

## Principles

- Open source dependencies only
- British English throughout; this codebase is the basis for any future translations
- Privacy by design — opt-in data collection only
- Give back to OSM

---

## Development Status

Phases 1 and 2 are complete. The backend is live at `https://morow.2e0fru.uk`.

Implemented: OSM map with PRoW overlay, OSM OAuth 2.0 login, GDPR consent screen,
activity profile selection, GPS trace recording, walk history with local SQLite storage,
GPX export, automatic OSM trace upload with queue and status tracking, base points system,
walked-path overlay, community stats screen, and a FastAPI backend with full walk submission
and rarity-tier endpoints. All tests pass; lint and build are clean.

Next: Phase 3 — gamification (rarity multipliers, badges, leaderboards).

See [`roadmap_and_todo_list.md`](roadmap_and_todo_list.md) for full progress and next steps.

---

## Getting Started

### Prerequisites

- [Flutter](https://docs.flutter.dev/get-started/install) — stable channel
- Android SDK (for Android builds) or Xcode 15+ (for iOS builds)
- A device or emulator running Android 6.0+ or iOS 14+

### Build

```bash
git clone https://github.com/chrisdebian/morow.git
cd morow
flutter pub get
flutter test                    # all tests must pass
flutter build apk --debug       # Android debug APK (emulator only, see below)
```

The bare `flutter build apk --debug` above points at the Android emulator's own loopback address
by default — it won't reach any backend from a real phone. To build and install a debug APK on a
real device, use `./scripts/build_debug_device.sh` instead, which bakes in the live backend URL.

### Backend (optional, for full-stack development)

The app works standalone against the live backend at `https://morow.2e0fru.uk` — most
contributors changing app-side code won't need to run a backend at all. Run one locally
only if you're changing backend endpoints or the database schema.

Prerequisites: Python 3.11 or newer (the live server runs 3.11), PostgreSQL (a `docker-compose.dev.yml` is provided for a
disposable local instance — no separate Postgres install needed).

```bash
cd backend
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
docker compose -f docker-compose.dev.yml up -d
cp .env.example .env             # then edit DATABASE_URL to match docker-compose.dev.yml
.venv/bin/alembic upgrade head
.venv/bin/uvicorn app.main:app --reload
```

See `backend/.env.example` for all required environment variables (database URL, OSM OAuth
credentials, JWT secret). Full architecture, data model, and API reference:
[`ARCHITECTURE.md`](ARCHITECTURE.md).

### Code quality

All four checks must pass before committing:

```bash
dart format --set-exit-if-changed .
flutter analyze --fatal-infos
flutter test --coverage
very_good_coverage --min-coverage 80
```

---

## Licence

MOROW is licenced under the [GNU General Public License v3.0](LICENCE).

> The documentation in this repository (README, REQUIREMENTS.md, roadmap) is also covered
> by GPLv3 unless otherwise stated.

**OSM contributions:** GPS traces and map data contributed to OpenStreetMap through MOROW
are subject to the standard [OpenStreetMap Contributor Terms](https://osmfoundation.org/wiki/Licence/Contributor_Terms)
and the [Open Database Licence (ODbL)](https://opendatacommons.org/licenses/odbl/) — exactly
as they would be from any other OSM contribution tool. The GPLv3 app licence and the ODbL
data licence are separate and complementary.

---

## Contributing

MOROW is in early development. See [`CONTRIBUTING.md`](CONTRIBUTING.md) for build steps,
test requirements, commit style, and code standards.

All tests must pass locally (`flutter test`) before opening a pull request.

If you have ideas or want to follow progress, watch this repository.

---

## Acknowledgements

- [OpenStreetMap](https://www.openstreetmap.org/) and all its contributors
- [Rob's OSM Stuff](https://osm.mathmos.net/prow/) — invaluable PRoW data and tooling
- The Ramblers [Don't Lose Your Way](https://www.ramblers.org.uk/get-involved/campaign-with-us/dont-lose-your-way-2026.aspx) campaign
- The original concept, documented in this
  [OSM diary entry](https://www.openstreetmap.org/user/chris_debian/diary/401813) (June 2023)
