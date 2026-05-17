# MOROW – Requirements

**Project:** MOROW (Maintaining Our Rights of Way)
**Status:** Draft — requirements gathering in progress
**Version:** 0.2 (Updated 2026-04-24)
**Language:** British English throughout. This document serves as the basis for any future translations.

> This document is a living record of requirements gathered before development begins.
> It will be updated as requirements are confirmed, refined, or added.
> No architecture or technology decisions are made here — those belong in `ARCHITECTURE.md`.

---

## Vision

MOROW is an open source Android app that gamifies walking Public Rights of Way (PRoW) in
the UK, with the dual purpose of encouraging people to use lesser-walked footpaths and
bridleways (for health, wellbeing, and path preservation) and improving the quality of
OpenStreetMap data through GPS trace uploads and map quality reporting.

---

## Goals

1. Encourage use of public footpaths and bridleways, particularly those at risk of falling
   into disuse.
2. Reward users for walking lesser-walked and previously unwalked paths.
3. Contribute GPS traces and map quality data back to OpenStreetMap.
4. Support the Ramblers "Don't Lose Your Way" initiative by encouraging use of reclaimed PRoW.
5. Be genuinely accessible — all path user types are equal citizens in MOROW's vision.
6. Give back to OSM — every walk should have the potential to improve the map.

---

## Non-Goals (v1)

- MOROW is not a general-purpose navigation app.
- MOROW does not replace dedicated OSM editors (iD, JOSM, StreetComplete).
- MOROW does not cover Scotland or Northern Ireland initially (different PRoW frameworks).
- MOROW does not support non-walking users (wheelchair users, cyclists, horse riders) in v1
  — but this is explicitly committed to on the roadmap and must not be made harder to add later.

---

## Platform

MOROW is Android only. This is a deliberate, principled decision based on MOROW's open
source philosophy:

- Apple's developer ecosystem requires proprietary tooling, mandatory Mac hardware, and an
  annual fee — incompatible with GPLv3 and open source first principles.
- Android supports F-Droid distribution, which is fully FOSS-aligned.
- Native Kotlin/Jetpack Compose is the preferred tech stack (to be confirmed in ARCHITECTURE.md).

**iOS:** Contributions from a developer with appropriate Apple ecosystem access are
explicitly welcome. The architecture should not unnecessarily prevent an iOS port.

---

## Users

### Primary users (v1)

**Walkers** — people who walk public footpaths and bridleways for leisure, health, or as
part of outdoor activities. Ranges from OSM enthusiasts (early adopters) to the general
public (later growth).

**OSM enthusiasts** are the target early adopter group. They will tolerate a rougher early
experience, give better feedback, and are more likely to contribute to the project itself.

### Future users (explicitly committed to on the roadmap)

- Wheelchair users and other mobility aid users
- Cyclists (bridleways, byways)
- Horse riders (bridleways, byways)
- Other path users

> **Principle:** These users are equal citizens in MOROW's vision. v1 serves walkers because
> scope must be managed, not because other users matter less. The data model and architecture
> must not make adding other user types harder.

---

## Functional Requirements

### Authentication

- REQ-AUTH-01: Users must be able to log in via OSM OAuth 2.0.
- REQ-AUTH-02: OSM OAuth must be the primary (and initially only) authentication method.
  OSM OAuth supports Google and other identity providers underneath, so no separate social
  login is required.
- REQ-AUTH-03: Authentication is required before any data is uploaded to OSM.
- REQ-AUTH-04: The app must function in a read-only / explore mode without authentication,
  to allow users to see the map and nearby paths before committing to login. *(TBC)*

### Map & Path Display

- REQ-MAP-01: The app must display an OSM-based map as its primary home screen.
- REQ-MAP-02: The map must be centred on the user's current location on first launch
  (after location permission is granted).
- REQ-MAP-03: Eligible public footpaths and bridleways must be visually highlighted on
  the map.
- REQ-MAP-04: The nearest eligible path must be surfaced easily to the user.
- REQ-MAP-05: Paths must be visually distinguished by their "walked" status
  (e.g. never walked in MOROW, walked recently, walked long ago).
- REQ-MAP-06: "Least used" Rights of Way near the user must be findable. *(requires own
  server — see open questions)*

### Eligible Paths

- REQ-PATH-01: Eligible paths in v1 are OSM ways tagged with `designation=public_footpath`
  or `designation=public_bridleway`.
- REQ-PATH-02: `prow_ref=*` tagging should be used where available to identify specific PRoW.
- REQ-PATH-03: The Definitive Map is a future data source, not a v1 dependency. Mismatches
  between Definitive Map and OSM data are a feature opportunity, not a problem.
- REQ-PATH-04: The path eligibility definition must be extensible to support other
  `designation=*` values (restricted_byway, byway_open_to_all_traffic, etc.) in future phases.

### Permissions

- REQ-PERM-01: The app must request fine-grained location permission on first launch,
  with a clear explanation of why it is needed.
- REQ-PERM-02: The app must request storage permission where required for GPX trace storage.
- REQ-PERM-03: Permissions must be requested in a logical, non-overwhelming sequence.

### Walk Recording

- REQ-WALK-01: Users must be able to record a GPS trace while walking a path.
- REQ-WALK-02: Recorded traces must be exportable as GPX.
- REQ-WALK-03: Users must be able to upload recorded GPS traces to OSM
  (via the OSM GPS traces API).
- REQ-WALK-04: Walk history must be stored locally on the device.
- REQ-WALK-05: Users must be able to specify whether they are walking or wheeling before
  or during a walk.

### Gamification

- REQ-GAME-01: Users earn points for walking eligible paths.
- REQ-GAME-02: Points are awarded per unit of distance walked (e.g. per 100 metres or per
  path segment — to be decided).
- REQ-GAME-03: Bonus points are awarded for paths that have not been walked recently
  (i.e. no MOROW GPS trace recorded for a defined period — threshold TBD).
- REQ-GAME-04: Bonus points are awarded for paths that have never been walked in MOROW
  (first-ever recorded walk).
- REQ-GAME-05: Bonus points are awarded for uploading a GPS trace to OSM.
- REQ-GAME-06: Enhanced bonus points are awarded to wheelchair/mobility aid users for
  walking accessible paths.
- REQ-GAME-07: "First to Map" status is awarded for the first MOROW walk of a path.
  Different "First to Map" badges are awarded for different user types.
- REQ-GAME-08: An in-app league table is provided to encourage more use of Rights of Way.
  *(Privacy implications must be considered — opt-in recommended.)*
- REQ-GAME-09: The points system must be transparent — users must understand why they
  earned the points they did.

### OSM & Community Integration

- REQ-OSM-01: The app should encourage use of StreetComplete for additional OSM
  contributions. *(e.g. a prompt when walking along a road.)*
- REQ-OSM-02: The app should provide a mechanism for users to report path issues to the
  relevant local council Highways Department. *(FixMyStreet integration to be investigated.)*
- REQ-OSM-03: The app should allow users to report bugs and feature requests from within
  the app. *(Initially a link to the Codeberg issue tracker is acceptable.)*

### Privacy & Data

- REQ-PRIV-01: Data collection must be opt-in. Users must explicitly consent before any
  data is shared beyond the device.
- REQ-PRIV-02: Users must be clearly informed what data is collected, where it is stored,
  and how it is used.
- REQ-PRIV-03: The app must comply with UK GDPR.
- REQ-PRIV-04: No proprietary analytics or crash-reporting tools may be used without
  explicit user consent (consistent with Architecture Principle #1 — open source first).
- REQ-PRIV-05: GPS traces and map data contributed to OpenStreetMap through MOROW are
  subject to the standard OSM Contributor Terms and the Open Database Licence (ODbL) —
  identical to any other OSM contribution. This must be clearly communicated to users
  during onboarding.

---

## Non-Functional Requirements

### Open Source

- NFR-OS-01: All dependencies must be open source. Proprietary dependencies are only
  permitted where no viable open source alternative exists, and must be documented with
  a rationale.
- NFR-OS-02: The app must be distributable via F-Droid (FOSS build flavour).
- NFR-OS-03: The app licence is GPLv3.

### Accessibility

- NFR-ACC-01: The app UI must meet WCAG 2.1 AA accessibility standards.
- NFR-ACC-02: The app must support system font scaling and high-contrast modes.
- NFR-ACC-03: The data model must not hardcode assumptions about user mobility type.

### Platform

- NFR-PLAT-01: The app must run on Android.
- NFR-PLAT-02: The minimum supported Android version is TBD (to be decided at architecture
  stage).
- NFR-PLAT-03: iOS is not in scope for v1, but the architecture should not unnecessarily
  prevent a future iOS port.

### Offline

- NFR-OFF-01: The app must function in a degraded but useful mode without an internet
  connection. At minimum, a previously loaded map area and recorded walk data must be
  available offline. *(Full offline support is a future phase; the architecture must not
  prevent it.)*

### Performance

- NFR-PERF-01: Map rendering must be smooth and responsive on mid-range devices.
- NFR-PERF-02: GPS trace recording must not have a significant impact on battery life.

### Localisation

- NFR-LOC-01: All user-facing text must be in British English as the base language.
- NFR-LOC-02: The codebase must support future translation into other languages.

---

## External Integrations

| System | Purpose | Priority | Phase |
|---|---|---|---|
| OpenStreetMap OAuth 2.0 | User authentication | Must | v1 |
| OSM Overpass API | Fetching eligible path data | Must | v1 |
| OSM GPS Traces API | Uploading recorded walks | Must | v1 |
| OSM Tile Server | Map rendering | Must | v1 |
| FixMyStreet | Reporting path issues to councils | Could | Future |
| StreetComplete | Encouraging broader OSM contributions | Could | Future |
| osm.mathmos.net | PRoW quality data reference | Should | Future |
| Ramblers "Don't Lose Your Way" | Reclaimed path data | Should | Future |
| Definitive Map (council GIS data) | Official PRoW reference | Could | Future (licensing TBC) |

---

## Historical Context

- **MapThePaths** (Nick Whitelegg, GPLv3, Kotlin/Android) was investigated as a potential
  starting point. Nick confirmed in 2026 that the project has not been worked on for a long
  time and that things would probably be done differently today. MOROW will therefore be a
  clean-start project, informed by but not based on MapThePaths.
- The original MOROW concept was documented in an
  [OSM diary entry](https://www.openstreetmap.org/user/chris_debian/diary/401813) (June 2023).
- A MoSCoW requirements table was produced during early investigation and has informed this
  document.

---

## Open Questions

1. **Backend:** Does MOROW require a server-side backend to track path walk history (needed
   for bonus points and league table), or can OSM GPS trace timestamps serve as a sufficient
   proxy? OSM infrastructure support is a possibility worth investigating once the project
   has traction.

2. **Tech stack:** Native Kotlin/Jetpack Compose is the preferred candidate for Android.
   To be confirmed in `ARCHITECTURE.md`.

3. **Points granularity:** Per 100 metres, or per path segment? To be decided.

4. **Leaderboard privacy:** If a league table is implemented, how is user privacy protected?
   Pseudonymous OSM usernames? Opt-in only?

5. **Definitive Map licensing:** Is GIS data from enough surveying authorities available
   under OGL v3 (ODbL-compatible) to make a Definitive Map integration viable?
   Reference: osm.mathmos.net/prow/open-data/

6. **FixMyStreet integration:** Is a suitable open source API available?

7. **Offline map tiles:** Which open source tile provider or self-hosting approach will
   be used?

8. **Monetisation / sustainability:** Ko-fi donations? None? To be decided.
