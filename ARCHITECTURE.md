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
subject to the [OpenStreetMap Contributor Terms](https://osmfoundation.org/wiki/Licence/Contributor_Terms)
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

**Decision:** Self-hosted Mythic Beasts VPS (UK) running PostgreSQL. Cloud
providers rejected (proprietary dependency, cost at scale). OSMF Operations WG does
not host third-party community apps — the right OSMF relationship is a microgrant
application to the Engineering Working Group (see `docs/osmf_microgrant_proposal.md`).

**Hosting:** Mythic Beasts Virtual Machine (~£5/month). UK-based, employee-owned,
subject to UK GDPR directly. No separate DPA required — covered by standard terms.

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

**Data residency:** Mythic Beasts UK data centre. UK GDPR applies directly.

**Privacy notice:** Must be written and published before launch. To be added as
`docs/privacy_notice.md` and linked from the app's first-run consent screen.

**Data retention:** Walk data is retained for as long as the user's account is
active. On account deletion, personal data is purged immediately (not after a
grace period, unless the user requests a grace period). Aggregate path statistics
(`ways` table) are retained indefinitely — they are not personal data.

---

#### API framework (✔)

**Decision:** FastAPI (Python) + asyncpg + Alembic, deployed via uvicorn behind nginx on the Mythic Beasts VPS.

**Alternatives considered and rejected:**

| Option | Reason rejected |
|--------|----------------|
| Go (stdlib / chi / Echo) | More verbose; smaller contributor base; error-handling patterns unfamiliar to the existing team; single-binary deployment advantage is irrelevant at MOROW's scale |
| Node.js (Express / Fastify) | No meaningful advantage over Python; npm dependency churn; larger runtime footprint |
| Django REST Framework | Too much scaffolding for a small, purpose-built API; ORM adds complexity without benefit given the hand-tuned SQL in the data model |

**Why FastAPI specifically:**

1. **Auto-generated OpenAPI documentation.** FastAPI produces a live `/docs` Swagger UI from type annotations alone — no manual spec maintenance. Essential for a community project where contributors need to understand the API surface without reading implementation code.
2. **Same stack as an active project in this workspace.** OSM Road Closures uses FastAPI. Patterns, idioms, and tooling carry over directly.
3. **Pydantic validation.** Request and response models are declared as Pydantic classes; invalid payloads are rejected with structured errors before reaching business logic.
4. **asyncpg for PostgreSQL.** async/await throughout — avoids thread-pool overhead at the uvicorn layer.
5. **Alembic for schema migrations.** Versioned, reviewable schema changes; critical for a long-lived project where the DB schema evolves across app versions.
6. **Community contributor accessibility.** Python is the most widely known language in the OSM and open-source mapping ecosystem. A contributor familiar with any OSM-adjacent Python project will be comfortable here immediately.

**Deployment:** uvicorn worker process managed by a systemd service; nginx reverse-proxy in front for TLS termination. No container orchestration — the VPS is simple enough that a single systemd unit is the right tool.

**Backend location:** `backend/` subdirectory within the MOROW repo. Keeping app and backend together means a single PR can span a new app feature and its supporting endpoint — the natural unit of work for a small team.

---

#### Authentication flow (✔)

The Flutter app handles the OSM OAuth 2.0 PKCE dance and receives an OSM access token. That token is exchanged for a MOROW-issued JWT:

1. App calls `POST /api/v1/auth/login` with the OSM access token.
2. Backend calls `https://api.openstreetmap.org/api/0.6/user/details.json` with that token — one OSM round-trip, only at login.
3. OSM returns the user's `id`, `display_name`, and account metadata.
4. Backend creates or updates the `users` row; records `consent_at` on first login.
5. Backend issues a signed MOROW JWT (HS256; 24-hour expiry; `sub` = OSM user ID) and returns it.
6. All subsequent requests carry `Authorization: Bearer <morow_jwt>`.
7. Backend verifies the JWT signature locally on every request — no DB lookup, no OSM round-trip.
8. When the JWT expires, the app re-exchanges the OSM token (step 1) for a fresh one.

**Why a MOROW JWT rather than forwarding the OSM token on every request?**
Validating an OSM token requires a round-trip to OSM's servers on every call — unacceptably slow and creates a hard dependency on OSM availability. A locally-verified JWT adds one exchange at login and nothing thereafter.

**JWT secret:** stored as an environment variable (`SECRET_KEY`) on the server; never committed to the repository. A `.env.example` file documents its existence.

---

#### API endpoint design — Phase 2 (✔)

Minimum endpoints for Phase 2 features (path walked status on map; community stats screen). All endpoints versioned under `/api/v1/`.

**Auth**

| Method | Path | Auth | Purpose |
|--------|------|------|---------|
| `POST` | `/api/v1/auth/login` | None | Exchange OSM token for MOROW JWT |

Request: `{ "osm_access_token": "xxxxxxxx" }`

Response:
```json
{
  "access_token": "eyJ...",
  "token_type": "bearer",
  "expires_in": 86400,
  "osm_user_id": 12345678,
  "display_name": "chris_debian"
}
```

---

**Walk submission**

| Method | Path | Auth | Purpose |
|--------|------|------|---------|
| `POST` | `/api/v1/walks` | Required | Submit a completed walk; receive points breakdown |

Request:
```json
{
  "started_at":   "2026-06-06T09:00:00Z",
  "ended_at":     "2026-06-06T10:30:00Z",
  "distance_m":   4500,
  "activity":     "walking",
  "osm_trace_id": 12345678,
  "ways": [
    { "osm_way_id": 123456, "distance_m": 200 },
    { "osm_way_id": 789012, "distance_m": 150 }
  ]
}
```

`osm_trace_id` is optional — present only if the GPS trace uploaded to OSM successfully. `activity` must be one of `walking | cycling | horse_riding | driving`.

Response:
```json
{
  "walk_id": "550e8400-e29b-41d4-a716-446655440000",
  "total_points": 45,
  "breakdown": [
    { "osm_way_id": 123456, "points": 30, "reason": "first_morow_walk" },
    { "osm_way_id": 789012, "points": 15, "reason": "distance" }
  ]
}
```

The backend processes walk submission in a single transaction: inserts the `walks` row, upserts each `ways` row (incrementing `walk_count`), inserts `walk_ways` rows, computes points, writes `points_events`. Partial walk data is never committed.

---

**Way status**

| Method | Path | Auth | Purpose |
|--------|------|------|---------|
| `POST` | `/api/v1/ways/status` | Required | Query rarity tier for a set of OSM way IDs |

POST rather than GET because the payload (way IDs for the current map view) may be hundreds of items; query-string encoding is impractical at that scale.

Request: `{ "way_ids": [123456, 789012, 345678] }`

Response:
```json
{
  "ways": [
    { "osm_way_id": 123456, "walk_count": 0,  "tier": "pioneer",     "walked_by_me": false },
    { "osm_way_id": 789012, "walk_count": 3,  "tier": "rare",        "walked_by_me": true  },
    { "osm_way_id": 345678, "walk_count": 12, "tier": "established", "walked_by_me": true  }
  ]
}
```

Way IDs not yet in the `ways` table (never walked on MOROW) are returned with `walk_count: 0, tier: "pioneer", walked_by_me: false`.

**Tier thresholds** (authoritative definition):

| Tier | Walk count | Points multiplier |
|------|-----------|------------------|
| `pioneer` | 0 — user would be the first | 3× |
| `rare` | 1–4 walks across all users | 2× |
| `established` | 5 or more walks | 1× |

---

**Community stats**

| Method | Path | Auth | Purpose |
|--------|------|------|---------|
| `GET` | `/api/v1/stats` | None | Aggregate community metrics (intentionally public) |

Query parameter: `period=YYYY-MM` for a specific month, or `period=all-time`. Defaults to current month.

Response:
```json
{
  "period": "2026-06",
  "traces_uploaded_to_osm": 142,
  "km_walked": 847,
  "new_paths_walked": 23,
  "active_users": 31,
  "breakdown_by_activity": {
    "walking":      { "km": 710, "users": 25 },
    "cycling":      { "km": 100, "users":  4 },
    "horse_riding": { "km":  37, "users":  2 },
    "driving":      { "km":   0, "users":  0 }
  }
}
```

Public with no auth — aggregate only, no personal data. Enables external dashboards, the README live badge (parking lot), and the cross-app contribution reporting standard proposal.

---

**User profile and GDPR endpoints**

| Method | Path | Auth | Purpose |
|--------|------|------|---------|
| `GET`    | `/api/v1/me`        | Required | Current user's profile and total points |
| `GET`    | `/api/v1/me/export` | Required | GDPR Article 15 — full data export (JSON download) |
| `DELETE` | `/api/v1/me`        | Required | GDPR Article 17 — right to erasure |

`GET /api/v1/me` response:
```json
{
  "osm_user_id":  12345678,
  "display_name": "chris_debian",
  "joined_at":    "2026-06-01T12:00:00Z",
  "total_points": 1240,
  "walks_count":  12,
  "km_walked":    45.3
}
```

`DELETE /api/v1/me`: cascades `walks`, `walk_ways`, `points_events` via `ON DELETE CASCADE`; sets `ways.first_walked_by = NULL` where this user was first; returns `204 No Content`. The `users.anonymised_at` timestamp is set before the cascade so any in-flight requests from that session fail gracefully.

---

**Deferred to Phase 3+:**
- `GET /api/v1/leaderboard` — opt-in leaderboard
- `GET /api/v1/me/walks` — per-user walk history
- `POST /api/v1/ways/{osm_way_id}/reports` — condition reports (Pathfinder badge trigger)

---

## Phase 3 — Gamification Specification

### Rarity tier computation

Tiers are assigned server-side when a walk is submitted (`POST /api/v1/walks`) and stored in `ways.walk_count` and `points_events.tier`. The rules are already live in the backend:

| Tier | Condition | Multiplier |
|------|-----------|-----------|
| Pioneer | First ever walk of this way (`walk_count` was 0) | 3× |
| Rare | Way walked 1–4 times total | 2× |
| Established | Way walked 5+ times | 1× |

`walk_count` is incremented atomically within the walk submission transaction. Tier assignment uses the count **before** increment so the pioneer who triggers a way from 0→1 always receives 3×.

**Refresh policy:** tiers are fixed at the time of walk submission and never retroactively changed. A user who Pioneer-walks a path keeps their 3× points even after others walk the same path and demote it to Rare. This is intentional — the reward reflects what the user achieved at that moment.

### Path completion definition

A way counts as "walked" when ≥ 60 % of its geometry is covered by the GPS trace, with points within 30 m of the centreline. Traces that clearly deviate from the path (average offset > 50 m across the covered segment) are rejected. These thresholds are implemented in the walk submission endpoint and stored as constants in `backend/app/services/walk_service.py`.

**Outstanding:** The 60 %/30 m thresholds are engineering estimates. They must be validated against real walks on curved and hilly PRoW before Phase 3 goes live. Record validation results here.

### Anti-cheating (minimum set before leaderboards)

All checks run server-side at walk submission:

1. **Speed sanity** — reject any trace segment where speed > 15 km/h (sustained over ≥ 30 s) for a footpath (`designation = public_footpath`). Higher limits for bridleway (horse/cycle) and BOAT.
2. **Teleport detection** — reject if any two consecutive GPS points are > 500 m apart and the time delta < 10 s.
3. **Duplicate submission** — reject a walk if its bounding box, distance, and start time are within 5 % of an existing walk by the same user submitted within the last 24 hours.
4. **Implausible coordinates** — reject if any point falls outside the UK bounding box (49.5–61.0 N, 8.2 W–2.0 E) for v1.

Flagged walks are stored with `status = 'flagged'` in the `walks` table for manual review; points are not awarded until status is cleared to `'verified'`. Initial threshold: flag rather than silently drop, so legitimate edge cases can be reviewed.

### Leaderboard privacy model

Leaderboards are **opt-in only**. Default is hidden. The opt-in flow:

1. User taps "Join leaderboard" in their profile screen.
2. App prompts: "Your display name on the leaderboard will be your OSM username. You can opt out at any time in Settings."
3. User confirms. `users.leaderboard_opt_in = TRUE` is set on the backend.
4. The `GET /api/v1/leaderboard` endpoint returns only opted-in users.

**Display name:** OSM username only — no real name, no location. GDPR lawful basis: consent. Consent recorded in `users.leaderboard_opt_in` alongside `users.consent_at`.

**Opt-out:** Setting `leaderboard_opt_in = FALSE` removes the user from all future leaderboard responses immediately. Historical leaderboard snapshots (if any are ever stored) must also redact the user — implement using `anonymised_at` pattern already in the schema.

### Badge mechanics

Badges are awarded server-side and stored in a `badges` table (to be created in Phase 3 migration):

```
badges(
  id            BIGSERIAL PRIMARY KEY,
  user_id       BIGINT REFERENCES users(id) ON DELETE CASCADE,
  badge_type    TEXT NOT NULL,        -- e.g. 'pioneer', 'explorer_10', 'distance_50km'
  awarded_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  context_id    BIGINT,               -- e.g. walk_id or way_id that triggered the award
  UNIQUE (user_id, badge_type)        -- no duplicates; override for repeatable badges
)
```

**v1 badges and triggers:**

| Badge | Trigger | Notes |
|-------|---------|-------|
| Pioneer | First ever walk of a specific way | Awarded per way; user can hold many |
| Explorer 10 | 10 distinct ways walked (cumulative) | One-time; checked at walk submission |
| Explorer 50 | 50 distinct ways walked | One-time |
| Explorer 100 | 100 distinct ways walked | One-time |
| Explorer 250 | 250 distinct ways walked | One-time |
| Distance 50 km | 50 km total walked on PRoW | One-time; sum of `walk.distance_m` |
| Distance 100 km | 100 km total | One-time |
| Distance 500 km | 500 km total | One-time |

Badges are checked inside the walk submission transaction. The `UNIQUE(user_id, badge_type)` constraint means the INSERT is idempotent — no double-awards even if the endpoint is called twice.

**Display:** badges are returned by `GET /api/v1/me` and displayed on the user profile screen. No push notifications in v1.

### Remoteness multiplier (Phase 3 extension)

See roadmap for definition. Implementation plan:

1. Add `remoteness_km NUMERIC(6,2)` column to `ways` table (migration required).
2. One-off enrichment job: for each way in `ways`, query Overpass for nearest `place=*` node (city/town/village/hamlet) using the way centroid. Store distance in `remoteness_km`.
3. Walk submission reads `remoteness_km` and applies the multiplier before writing to `points_events`. Multiplier stacks with rarity tier.
4. Map display: ways with `remoteness_km > 5` receive a gold/amber visual treatment (exact rendering TBD in UI design pass).

The enrichment job runs once at migration time and incrementally for new ways as they are first submitted. OSM `place=*` data changes rarely enough that quarterly re-enrichment is sufficient.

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

