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

**Primary source:** OpenStreetMap. Eligible paths are identified by the OSM `designation` tag. The four recognised values are:

| OSM designation | Route type |
|---|---|
| `public_footpath` | Footpath |
| `bridleway` | Bridleway |
| `restricted_byway` | Restricted Byway |
| `byway_open_to_all_traffic` | Byway Open to All Traffic (BOAT) |

The `prow_ref=*` tag is used to cross-reference paths against the Definitive Map (see below).

**Geographic scope:** England and Wales only in v1. Scotland operates under the Land Reform (Scotland) Act 2003, which grants a general right to roam across most land — the colour-coded PRoW system does not apply there. Northern Ireland has its own distinct PRoW framework. Both are deferred to a later phase.

**Definitive Map data:** The Definitive Map (the legal record of PRoW in England and
Wales) is a future phase. Licensing is complex and varies by local authority. When
available under Open Government Licence v3, OGL v3 and ODbL are compatible for
combined use. Investigation deferred to a later phase.

---


---

## Map Colour Convention (✔)

**Decision:** Path colours on the MOROW map follow the real-world waymark arrow colour convention used on physical signage across England and Wales.

| Colour | OSM designation | Permitted users |
|---|---|---|
| Yellow |  | Walkers and mobility aid users only |
| Blue |  | Walkers, mobility aids, horse riders, cyclists |
| Purple |  | Walkers, mobility aids, cyclists, horse riders, horse-drawn vehicles (no motorised) |
| Red |  | All users, including motorised vehicles |

**Why follow the real-world convention?** MOROW users will encounter these coloured arrows on wooden posts and signs in the field. Using the same colours in the app reinforces recognition and reduces cognitive load — a yellow path on screen is the same path the user sees signed in yellow on the ground.

**Reference:** These colours are standardised across England and Wales. Scotland does not use this system (see Data Sources above).

## Open Questions

These decisions are not yet settled. No code should be written that assumes an answer
to any of them.

### Backend approach (✔)

**Decision:** Self-hosted Hetzner VPS (EU data centre) running PostgreSQL. Cloud
providers rejected (proprietary dependency, cost at scale). OSMF Operations WG does
not host third-party community apps — the right OSMF relationship is a microgrant
application to the Engineering Working Group (see `docs/osmf_microgrant_proposal.md`).

**Hosting:** Hetzner CAX11 (2 ARM vCPUs, 4 GB RAM, 40 GB NVMe, ~£4–5/month).
EU data centre required for GDPR compliance. Hetzner provides a standard Data
Processing Agreement (DPA) — this must be signed before launch.

**Database:** PostgreSQL. No PostGIS required (spatial matching done client-side —
see below).

---

#### Data model (✔)

The backend stores only what cannot live on a single device: cross-user walk
history, path statistics, and leaderboard scores. GPS traces and OSM edits go
directly to OpenStreetMap's own APIs and never touch the MOROW backend.

```
users
  osm_user_id         bigint        PRIMARY KEY   -- from OSM OAuth; never store passwords
  display_name        text                        -- cached from OSM, refreshed on login
  joined_at           timestamptz
  consent_at          timestamptz                 -- GDPR: when user agreed to data collection
  consent_version     integer                     -- GDPR: which privacy notice version they accepted
  anonymised_at       timestamptz   NULLABLE      -- set on account deletion before hard purge
  default_activity    text          DEFAULT 'walking'
                                                  -- user's chosen profile; drives eligible way types
                                                  -- 'walking' | 'cycling' | 'horse_riding' | 'driving'

ways
  osm_way_id          bigint        PRIMARY KEY   -- OSM way ID; rows created on first walk
  designation         text                        -- OSM designation tag value at time of first walk
                                                  -- 'public_footpath' | 'bridleway' |
                                                  -- 'restricted_byway' | 'byway_open_to_all_traffic'
  walk_count          integer       DEFAULT 0     -- total walks across all users and activity types
  last_walked_at      timestamptz
  first_walked_at     timestamptz
  first_walked_by     bigint        REFERENCES users  -- NULL after account deletion (anonymised)

walks
  walk_id             uuid          PRIMARY KEY
  user_id             bigint        REFERENCES users ON DELETE CASCADE
  activity            text                        -- activity for this walk (may differ from default)
                                                  -- 'walking' | 'cycling' | 'horse_riding' | 'driving'
  started_at          timestamptz
  ended_at            timestamptz
  distance_m          integer
  osm_trace_id        bigint        NULLABLE      -- OSM GPS trace ID, if uploaded by user

walk_ways                                         -- which OSM way segments this walk covered
  walk_id             uuid          REFERENCES walks ON DELETE CASCADE
  osm_way_id          bigint        REFERENCES ways
  distance_m          integer                     -- metres of this way covered
  PRIMARY KEY (walk_id, osm_way_id)

points_events                                     -- audit trail; source of truth for all scores
  id                  bigserial     PRIMARY KEY
  user_id             bigint        REFERENCES users ON DELETE CASCADE
  walk_id             uuid          REFERENCES walks ON DELETE CASCADE
  osm_way_id          bigint        REFERENCES ways
  points              integer
  reason              text          -- 'distance' | 'first_morow_walk' | 'rare_path' | 'condition_report'
  earned_at           timestamptz
```

**Activity type → eligible OSM designations:**

| User activity | Eligible `designation` values |
|---------------|-------------------------------|
| Walking | `public_footpath`, `bridleway`, `restricted_byway`, `byway_open_to_all_traffic` |
| Cycling | `bridleway`, `restricted_byway`, `byway_open_to_all_traffic` |
| Horse riding | `bridleway`, `restricted_byway`, `byway_open_to_all_traffic` |
| Driving (4x4) | `byway_open_to_all_traffic` only |

The activity filter is applied client-side when rendering the map (only eligible ways are
highlighted) and server-side when validating a walk submission. This table is the
authoritative definition — any change to it is a breaking change.

**Leaderboard:** A single combined leaderboard ranks by total points across all activities.
User profiles show a per-activity breakdown. Activity-specific leaderboards can be added
in a later phase if demand warrants it.

**Leaderboard query:**
```sql
SELECT user_id, SUM(points) AS total
FROM points_events
GROUP BY user_id
ORDER BY total DESC;
```

Points are stored as events (not a running total) so the leaderboard can always be
recalculated from scratch if the scoring formula changes.

---

#### Spatial matching: client-side (✔)

The client already holds the OSM map data needed to display footpaths. It computes
which OSM way IDs the GPS trace overlaps and sends the resulting list to the backend.
The backend records the ways — no PostGIS or server-side geometry processing needed.

**Spoofing risk:** a determined cheater could submit fake way IDs. Mitigation: the
GPS trace is simultaneously uploaded to OSM, creating a permanent public audit trail.
Server-side validation can be added in a later phase if abuse becomes a problem.

---

#### GDPR compliance (✔)

Walk history (`walk_ways`) is personal data — it records where a user was and when.
GDPR applies to all UK and EU users.

**Lawful basis:** Consent (Article 6(1)(a)). Users explicitly agree to data collection
before their first walk. The `users.consent_at` and `users.consent_version` fields
record this.

**Right to erasure (Article 17):** Account deletion cascades through `walks`,
`walk_ways`, and `points_events` via `ON DELETE CASCADE`. The `ways` table is
aggregate (not personal) — walk counts are preserved. The `first_walked_by` field
is set to NULL (anonymised, not deleted) so path statistics remain intact.

**Right of access (Article 15):** A data export endpoint must be provided at launch.
It returns all of a user's walks, walk_ways, and points_events as a downloadable file.

**Data minimisation (Article 5(1)(c)):** The backend stores only what the
gamification features require. No precise GPS coordinates are stored server-side —
only OSM way IDs and distances.

**Data residency:** Hetzner EU data centre. A signed DPA with Hetzner is required
before any personal data is processed.

**Privacy notice:** Must be written and published before launch. To be added as
`docs/privacy_notice.md` and linked from the app's first-run consent screen.

**Data retention:** Walk data is retained for as long as the user's account is
active. On account deletion, personal data is purged immediately (not after a
grace period, unless the user requests a grace period). Aggregate path statistics
(`ways` table) are retained indefinitely — they are not personal data.

---

## Community Contribution Reporting

A regular, public record of MOROW's collective OSM contribution serves two purposes:
it demonstrates the app's value to the OSM community and to prospective users, and it
creates accountability — the project cannot claim to improve OSM without showing the
numbers.

**What can be reported, derived entirely from non-personal aggregate data:**

| Metric | Source |
|--------|--------|
| GPS traces uploaded to OSM this month | Count of `walks.osm_trace_id IS NOT NULL` |
| Total km of PRoW recorded | SUM of `walks.distance_m` |
| New paths walked for the first time | COUNT of `ways` WHERE `first_walked_at` in period |
| Paths walked after 12+ months of inactivity | `ways` WHERE gap between `last_walked_at` and prior walk > 1 year |
| Condition reports submitted | `points_events` WHERE reason = 'condition_report' |
| Active users this month | COUNT DISTINCT `walks.user_id` in period |
| Breakdown by activity type | GROUP BY `walks.activity` |

None of these figures are personal data — they are community aggregates and can be
published freely.

**Delivery formats (phased):**

1. **In-app stats screen (Phase 2)** — a simple "Community" tab showing monthly totals
   and a running all-time counter. Gives every user a sense of collective impact.

2. **Public API endpoint (Phase 3)** — a JSON endpoint at `/api/v1/stats?period=monthly`
   returning the aggregate metrics above. This allows the data to be consumed by
   external tools, dashboards, and other apps.

3. **Monthly OSM diary / blog post (Phase 3)** — a brief community update posted to the
   OSM diary. Keeps the OSM community informed and builds the project's credibility
   ahead of the OSMF microgrant application and any SotM presentation.

**Cross-app contribution reporting:**
The public API endpoint design should be proposed as a lightweight standard that any
OSM-contributing app could implement — StreetComplete, Every Door, MapComplete, and
others each have their own contribution metrics that are currently not comparable or
aggregatable. A simple common JSON schema (`app_name`, `period`, `traces_uploaded`,
`edits_made`, `active_users`, etc.) would allow a meta-dashboard to show the OSM
community the combined value of all contribution tools. This idea is worth raising on
the OSM community forum and with the StreetComplete maintainers once MOROW has a
working implementation to point to.

---


---

## Map Colour Convention (✔)

**Decision:** Path colours on the MOROW map follow the real-world waymark arrow colour convention used on physical signage across England and Wales.

| Colour | OSM designation | Permitted users |
|---|---|---|
| Yellow |  | Walkers and mobility aid users only |
| Blue |  | Walkers, mobility aids, horse riders, cyclists |
| Purple |  | Walkers, mobility aids, cyclists, horse riders, horse-drawn vehicles (no motorised) |
| Red |  | All users, including motorised vehicles |

**Why follow the real-world convention?** MOROW users will encounter these coloured arrows on wooden posts and signs in the field. Using the same colours in the app reinforces recognition and reduces cognitive load — a yellow path on screen is the same path the user sees signed in yellow on the ground.

**Reference:** These colours are standardised across England and Wales. Scotland does not use this system (see Data Sources above).

## Open Questions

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

### Sustainability model (✔)

**Decision:** Ko-fi, for voluntary donations to cover backend hosting costs.

Ko-fi was chosen over Buy Me a Coffee (0% commission vs 5%) and Open Collective
(too formal for a solo project at this stage). The framing is identical to the user
— a small coffee-cup donation to keep the server running.

**Where the link appears:**
- README.md — a Ko-fi badge alongside the licence badge
- In-app About screen — a single "Support MOROW" button linking to the Ko-fi page

The donation ask is always framed around hosting costs, not development time.
MOROW is free, open source, and will remain so regardless of donation levels.

**Outstanding:** Ko-fi account not yet created; badge and in-app link not yet added. Required before launch.

