# MOROW — Architecture

This document records settled architecture decisions and the reasoning behind them.
Open questions are listed at the end.

Decisions are never deleted — they are marked `(✔)` when settled. Understanding
*why* a decision was made is as important as the decision itself, especially for
future contributors who weren't part of the conversation.

---

## Platforms and Framework (✔)

**Decision:** Android-first development using Flutter (Dart). iOS support is designed
in from day one and open to community contributors.

**Lead platform:** Android. The primary developer uses Android hardware and does not
hold an Apple Developer account. Android is the only platform that will be actively
built and tested by the core team.

**Framework:** Flutter. The same Dart codebase compiles to both Android and iOS.

**Why Flutter, not native Kotlin/Android?**

A native Android app would require an iOS contributor to rewrite the entire application
in Swift/SwiftUI from scratch — UI, maps, GPS recording, gamification logic, OSM OAuth,
everything. That is an unreasonable barrier for a community volunteer.

Flutter shares all of that between platforms. An iOS contributor with Apple hardware
needs only to:

- Set up Apple signing and certificates on their own machine
- Add iOS-specific permission strings (`NSLocationWhenInUseUsageDescription`, etc.)
- Swap any Android-only plugins for cross-platform equivalents (see plugin policy below)
- Test on iOS hardware

The business logic, UI, data models, and OSM integration require no changes at all.

**Why Flutter, not Kotlin Multiplatform (KMM)?**

KMM shares only the business logic layer in Kotlin. Each platform still requires its
own UI — Jetpack Compose for Android, SwiftUI for iOS. An iOS contributor would still
need to write the full iOS UI from scratch, which is nearly as large a task as a full
rewrite. Flutter's shared UI layer is the key advantage for a project where the iOS
path depends on a future volunteer.

**Plugin policy:** Always prefer well-maintained cross-platform Flutter plugins over
Android-specific libraries. Examples: `geolocator` for location, `flutter_map` for
OSM tile rendering, `flutter_secure_storage` for credentials. This keeps the iOS path
clear from the first line of code.

---

## Licensing (✔)

**App code:** GNU General Public License v3.0 (GPLv3). See `LICENCE`.

**OSM data contributions:** GPS traces and map edits contributed through MOROW are
subject to the [OpenStreetMap Contributor Terms](https://www.openstreetmap.org/contributor_terms)
and the [Open Database Licence (ODbL)](https://opendatacommons.org/licenses/odbl/).
These are accepted by the user at account creation via OSM OAuth 2.0 login — exactly
as they would be from any other OSM contribution tool.

**These licences do not conflict.** GPLv3 governs the app's source code. ODbL governs
the map data that MOROW contributes to OpenStreetMap. They apply to entirely different
things. No dual-licensing of the app code is needed or appropriate.

---

## Authentication (✔)

**Decision:** OSM OAuth 2.0 only. No separate MOROW account system.

Users log in with their existing OSM account. OSM's OAuth 2.0 implementation supports
social login providers (Google, etc.) underneath, so users without an OSM account can
create one using a Google account if they prefer. MOROW never sees or stores passwords.

This approach also means GPS trace uploads and OSM edits are attributed to the user's
real OSM account — exactly the contribution behaviour MOROW is designed to encourage.

---

## Data Sources (✔)

**Primary source:** OpenStreetMap. Eligible paths are identified by the OSM tags
`designation=public_footpath` and `prow_ref=*`.

**Definitive Map data:** The Definitive Map (the legal record of PRoW in England and
Wales) is a future phase. Licensing is complex and varies by local authority. When
available under Open Government Licence v3, OGL v3 and ODbL are compatible for
combined use. Investigation deferred to a later phase.

---

## Open Questions

These decisions are not yet settled. No code should be written that assumes an answer
to any of them.

### Backend approach

The gamification league table, "first to walk" status, and path recency colour-coding
all require a central store of walk history. This cannot live only on a single device.

Options under consideration:

| Option | Pros | Cons |
|--------|------|------|
| Self-hosted VPS (e.g. Hetzner) | Full control, low cost, open source stack | Maintenance burden on core team |
| Cloud provider (AWS/GCP) | Managed, scalable | Cost, proprietary dependency |
| OSMF infrastructure | Aligned with mission, community credibility | Not guaranteed; requires proposal and relationship |

**Recommended next step:** Approach the OSMF Operations Working Group before any
architecture is locked. Even if OSMF hosting is not available, the conversation is
worth having early.

### Gamification mechanics

The scoring system is not yet defined in detail:

- Points scale (distance-based? segment-based?)
- Bonus multiplier for rarely-walked paths — what counts as "rarely walked"?
- First-ever MOROW walk bonus — how is "first ever" determined server-side?
- Badges and achievements — scope and triggers
- Leaderboard — privacy implications; opt-in vs. opt-out

### OSM contribution method

How walk data is returned to OSM:

- GPX trace upload (simplest; already an OSM API feature)
- Direct OSM API edits (higher data quality; higher complexity and risk)
- StreetComplete-style prompted tasks (richest contribution; most complex UX)
- Combination of the above

### Offline capability

Rural footpaths are often in areas with poor mobile signal. The scope of offline
support (tile caching, trace recording, deferred upload) is not yet defined.

### Sustainability model

How the project sustains itself long-term: Ko-fi, Open Collective, donations button,
none. Affects app store listing and CONTRIBUTING.md.
