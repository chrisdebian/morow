# MOROW – Requirements

**Project:** MOROW (Maintaining Our Rights of Way)
**Status:** Draft — requirements gathering in progress
**Version:** 0.1 (Created 2026-03-19)
**Language:** British English throughout. This document serves as the basis for any future translations.

> This document is a living record of requirements gathered before development begins.
> It will be updated as requirements are confirmed, refined, or added.
> No architecture or technology decisions are made here — those belong in `ARCHITECTURE.md`.

---

## Vision

MOROW is an open source, cross-platform mobile app that gamifies walking Public Rights of Way
(PRoW) in the UK, with the dual purpose of encouraging people to use lesser-walked footpaths
(for health, wellbeing, and path preservation) and improving the quality of OpenStreetMap data
through GPS trace uploads and map quality reporting.

---

## Goals

1. Encourage use of public footpaths, particularly those at risk of falling into disuse.
2. Reward users for walking lesser-walked and previously unwalked paths.
3. Contribute GPS traces and map quality data back to OpenStreetMap.
4. Support the Ramblers "Don't Lose Your Way" initiative by encouraging use of reclaimed PRoW.
5. Be genuinely accessible — all path user types are equal citizens in MOROW's vision.

---

## Non-Goals (v1)

- MOROW is not a general-purpose navigation app.
- MOROW does not replace dedicated OSM editors (iD, JOSM, StreetComplete).
- MOROW does not cover Scotland or Northern Ireland initially (different PRoW frameworks).
- MOROW does not support non-path users (cyclists, horse riders) in v1 — but this is explicitly
  committed to on the roadmap and must not be made harder to add later.

---

## Users

### Primary users (v1)

**Walkers** — people who walk public footpaths for leisure, health, or as part of outdoor
activities. Ranges from OSM enthusiasts (early adopters) to general public (later growth).

**OSM enthusiasts** are the target early adopter group. They will tolerate a rougher experience,
give better feedback, and are more likely to contribute to the project itself.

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
  to allow users to see the map and nearby paths before committing to login.
  *(TBC — to be confirmed in requirements phase)*

### Map & Path Display

- REQ-MAP-01: The app must display an OSM-based map as its primary home screen.
- REQ-MAP-02: The map must be centred on the user's current location on first launch
  (after location permission is granted).
- REQ-MAP-03: Eligible public footpaths must be visually highlighted on the map.
- REQ-MAP-04: The nearest eligible path must be surfaced easily to the user.
- REQ-MAP-05: Paths must be visually distinguished by their "walked" status
  (e.g. never walked, walked recently, walked long ago).

### Eligible Paths

- REQ-PATH-01: An eligible path is any OSM way tagged with `designation=public_footpath`.
- REQ-PATH-02: `prow_ref=*` tagging should be used where available to identify specific PRoW.
- REQ-PATH-03: The Definitive Map is a future data source, not a v1 dependency.
  Mismatches between Definitive Map and OSM data are a feature opportunity, not a problem.
- REQ-PATH-04: The path eligibility definition must be extensible to support other
  `designation=*` values (bridleway, restricted_byway, etc.) in future phases.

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

### Gamification

- REQ-GAME-01: Users earn points for walking eligible paths.
- REQ-GAME-02: Points are awarded per unit of distance walked (e.g. per 100 metres).
- REQ-GAME-03: Bonus points are awarded for paths that have not been walked recently
  (i.e. no MOROW GPS trace recorded for a defined period).
- REQ-GAME-04: Bonus points are awarded for paths that have never been walked in MOROW
  (first-ever recorded walk).
- REQ-GAME-05: The points system must be transparent — users must be able to understand
  why they earned the points they did.
- REQ-GAME-06: (TBD) Leaderboards — to be decided; privacy implications must be considered.
- REQ-GAME-07: (TBD) Badges / achievements — to be scoped in Phase 3.

### Privacy & Data

- REQ-PRIV-01: Data collection must be opt-in. Users must explicitly consent before
  any data is shared beyond the device.
- REQ-PRIV-02: Users must be clearly informed what data is collected, where it is stored,
  and how it is used.
- REQ-PRIV-03: The app must comply with UK GDPR.
- REQ-PRIV-05: GPS traces and map data contributed to OpenStreetMap through MOROW are subject
  to the standard OSM Contributor Terms and the Open Database Licence (ODbL) — identical to
  any other OSM contribution. This is separate from the GPLv3 app licence and must be clearly
  communicated to users during onboarding.

---

## Non-Functional Requirements

### Open Source

- NFR-OS-01: All dependencies must be open source. Proprietary dependencies are only
  permitted where no viable open source alternative exists, and must be documented
  with a rationale.
- NFR-OS-02: The app must be distributable via F-Droid (FOSS build flavour).

### Accessibility

- NFR-ACC-01: The app UI must meet WCAG 2.1 AA accessibility standards.
- NFR-ACC-02: The app must support system font scaling and high-contrast modes.
- NFR-ACC-03: The data model must not hardcode assumptions about user mobility type.

### Platform

- NFR-PLAT-01: The app must run on Android and iOS.
- NFR-PLAT-02: The minimum supported Android version is TBD (to be decided at architecture stage).
- NFR-PLAT-03: The minimum supported iOS version is TBD.

### Offline

- NFR-OFF-01: The app must function in a degraded but useful mode without an internet connection.
  At minimum, a previously loaded map area and recorded walk data must be available offline.
  *(Full offline support is a future phase; the architecture must not prevent it.)*

### Performance

- NFR-PERF-01: Map rendering must be smooth and responsive on mid-range devices.
- NFR-PERF-02: GPS trace recording must not have a significant impact on battery life.

---

## External Integrations

| System | Purpose | Phase |
|---|---|---|
| OpenStreetMap OAuth 2.0 | User authentication | v1 |
| OSM Overpass API | Fetching eligible path data | v1 |
| OSM GPS Traces API | Uploading recorded walks | v1 |
| OSM Tile Server | Map rendering | v1 |
| osm.mathmos.net | PRoW quality data reference | Future |
| Ramblers "Don't Lose Your Way" | Reclaimed path data | Future |
| Definitive Map (council GIS data) | Official PRoW reference | Future (licensing TBC) |

---

## Open Questions

These must be answered before or during Phase 1:

1. **Backend:** Does MOROW require a server-side backend to track path walk history (needed for
   bonus points), or can OSM GPS trace timestamps serve as a sufficient proxy?
   — *OSM infrastructure support is a possibility worth investigating once the project has traction.*

2. **Tech stack:** Flutter is the current leading candidate for cross-platform development.
   Alternatives should be evaluated against Architecture Principle #1 (open source first).

3. **App licence:** GPLv3. (✔ confirmed)

4. **Definitive Map licensing:** Is the GIS data from enough surveying authorities available
   under OGL v3 (ODbL-compatible) to make a Definitive Map integration viable?
   Reference: osm.mathmos.net/prow/open-data/

5. **Leaderboard privacy:** If a leaderboard is implemented, how is user privacy protected?
   Pseudonymous OSM usernames? Opt-in only?

6. **Offline map tiles:** Which open source tile provider or self-hosting approach will be used?
