# MOROW — Maintaining Our Rights of Way

> **Status:** Early development — requirements and planning phase.
> The app is not yet available for download.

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
- Support the Ramblers [Don't Lose Your Way](https://www.ramblers.org.uk/go-walking/paths-for-everyone/dont-lose-your-way.aspx) campaign

---

## Features (planned)

- OSM-based map with public footpaths highlighted
- GPS trace recording and upload to OpenStreetMap
- Points for every path walked — bonus points for paths walked rarely or never before
- OSM OAuth 2.0 login (no separate account required)
- Map quality reporting (blocked paths, missing signs, tagging errors)

---

## Non-Goals

- MOROW is not a general-purpose navigation app
- MOROW does not replace OSM editors such as iD, JOSM, or StreetComplete
- MOROW does not cover Scotland or Northern Ireland in v1 (different PRoW frameworks apply)

---

## Accessibility

Walkers are supported in v1. Wheelchair users, cyclists, horse riders, and other path users
are explicitly committed to on the roadmap — they are equal citizens in MOROW's vision,
not afterthoughts.

---

## Platforms

**Lead platform: Android.** The primary developer uses Android hardware; the project is built and tested on Android first.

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

MOROW is in the requirements and planning phase. See
[`roadmap_and_todo_list.md`](roadmap_and_todo_list.md) for current progress and next steps,
and [`REQUIREMENTS.md`](REQUIREMENTS.md) for the full requirements document.

---

## Licence

MOROW is licenced under the [GNU General Public License v3.0](LICENCE).

> The documentation in this repository (README, REQUIREMENTS.md, roadmap) is also covered
> by GPLv3 unless otherwise stated.

**OSM contributions:** GPS traces and map data contributed to OpenStreetMap through MOROW
are subject to the standard [OpenStreetMap Contributor Terms](https://www.openstreetmap.org/contributor_terms)
and the [Open Database Licence (ODbL)](https://opendatacommons.org/licenses/odbl/) — exactly
as they would be from any other OSM contribution tool. The GPLv3 app licence and the ODbL
data licence are separate and complementary.

---

## Contributing

MOROW is not yet accepting contributions — the codebase does not exist yet. Once development
begins, a `CONTRIBUTING.md` will be added with full guidance.

In the meantime, if you have ideas or want to follow progress, watch this repository.

---

## Acknowledgements

- [OpenStreetMap](https://www.openstreetmap.org/) and all its contributors
- [Rob's OSM Stuff](https://osm.mathmos.net/prow/) — invaluable PRoW data and tooling
- The Ramblers [Don't Lose Your Way](https://www.ramblers.org.uk/go-walking/paths-for-everyone/dont-lose-your-way.aspx) campaign
- The original concept, documented in this
  [OSM diary entry](https://www.openstreetmap.org/user/chris_debian/diary/401813) (June 2023)
