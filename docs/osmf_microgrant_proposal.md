# OSMF Engineering Microgrant Proposal — MOROW

**Status:** Draft — do not submit until Phase 1 is complete and the 2026 programme opens.

**Programme:** OSMF Engineering Working Group Microgrant
**Contact:** engineering@osmfoundation.org
**Application route:** GitHub issue on osmfoundation/ewg_bidding

---

## About the applicant

Chris Andrews (OSM username: chris_debian) is an amateur radio operator and OpenStreetMap
contributor based in the UK. He has contributed to OSM mapping and has been active in the
open source community. MOROW is being developed as a solo project with the explicit aim
of attracting community co-contributors, particularly for iOS support.

---

## Project summary

**MOROW** (Maintaining Our Rights of Way) is an open-source Android app that gamifies the
walking of Public Rights of Way (PRoW) across England and Wales, whilst contributing GPS
traces and map quality data directly to OpenStreetMap.

- **Repository:** https://codeberg.org/morow/morow (GPLv3)
- **Platform:** Android (Flutter); iOS extensible by community contributors
- **Auth:** OSM OAuth 2.0 — no separate account required

---

## The problem MOROW addresses

Thousands of public footpaths across England and Wales are falling into disuse. Overgrown,
unsigned, or blocked paths risk being legally extinguished — but disuse is often simply
because walkers do not know they exist or have no reason to choose them over more familiar
routes.

Simultaneously, OSM coverage of PRoW is incomplete and inconsistently tagged. Many paths
lack `prow_ref` values; some are missing entirely; conditions on the ground (blocked gates,
fallen trees, missing waymarkers) are not recorded. The Definitive Map — the legal record
of PRoW — is patchily digitised and rarely cross-referenced with OSM.

---

## How MOROW benefits OSM

Every MOROW walk produces direct, quantifiable OSM improvements:

1. **GPS traces** — every recorded walk uploads a GPX trace to OSM, improving position
   accuracy for paths that have few or no existing traces. Lesser-walked paths (the ones
   MOROW incentivises most heavily) are precisely the ones with the fewest existing traces.

2. **Path condition reports** — walkers can flag blocked paths, missing waymarkers, and
   incorrect OSM tags directly from the app. Reports are structured for easy OSM editing.

3. **First-walk data** — the gamification mechanic awards bonus points for paths with no
   recent MOROW trace. This systematically directs walkers toward paths that are under-mapped
   and at risk of disuse, creating a virtuous cycle: the app is most rewarding precisely
   where OSM data is weakest.

4. **PRoW reference data** — MOROW will prompt walkers to confirm or add `prow_ref` tags
   for paths they walk, improving the completeness of the OSM PRoW dataset.

The net effect: MOROW turns recreational walking into a distributed, gamified OSM survey of
England and Wales's 140,000 miles of public footpaths.

---

## Technical approach

- **Framework:** Flutter (Dart) — open source, cross-platform, single codebase
- **Maps:** `flutter_map` (open source Flutter OSM tile renderer) + OSM tile providers
- **Location:** `geolocator` (cross-platform Flutter plugin)
- **Auth:** OSM OAuth 2.0 via `flutter_appauth`
- **Backend:** Lightweight self-hosted server (Hetzner VPS) for walk history, "first walk"
  status, and leaderboard data — nothing that could not be replicated or forked
- **Licence:** GPLv3
- **Repository:** Codeberg (primary); no proprietary dependencies

All dependencies are open source. MOROW will be submitted to F-Droid (no proprietary build
flavour required).

---

## What we are asking for

A modest grant to cover infrastructure costs during the initial development and launch phases:

| Item | Cost | Notes |
|------|------|-------|
| Hetzner VPS — backend server (2 years) | £TBD | Size to be determined once backend requirements are defined (see open question below) |
| State of the Map conference attendance | £400 | Travel + registration to present MOROW to the OSM community |
| **Total** | **£TBD** | Well within the £6,000 per-project limit |

We are not requesting payment for development time. All development is contributed
voluntarily. App code is hosted on Codeberg (free, open source). The grant covers only
the backend hosting cost and conference attendance — the costs that would otherwise
prevent a solo volunteer developer from launching and sustaining an open-source OSM
contribution tool.

> **Open question — backend requirements:** The backend is needed for walk history,
> "first walk" status, path recency, and leaderboard data. The exact data model, expected
> user load, and storage requirements have not yet been sized. This section will be
> completed once the backend architecture is defined (Phase 0 open question). The VPS
> line item above is a placeholder pending that decision.

---

## Timeline

| Milestone | Target |
|-----------|--------|
| Phase 0 complete (requirements, architecture) | Done |
| Phase 1: working Android app (map + GPS trace + OSM upload) | 3–4 months after Phase 0 |
| Microgrant submission | When Phase 1 is complete |
| Phase 2: gamification + leaderboard (requires backend) | 2–3 months after Phase 1 |
| F-Droid submission | End of Phase 2 |
| State of the Map presentation | Next SotM after Phase 2 |

---

## Why now

We are submitting this proposal early — before the app is complete — to establish a
relationship with the OSMF community and to receive feedback on our approach before
architectural decisions are locked in. The grant funds are not needed until Phase 2
(when the backend goes live), so there is no pressure to receive them immediately.

If the jury prefers to wait until Phase 1 is demonstrably complete, we are happy to
resubmit with a working app to show.

---

## Notes for revision before submission

- Replace "3–4 months after Phase 0" with actual dates once Phase 1 is underway
- Add link to working Phase 1 demo or video walkthrough
- Add OSM username and any relevant OSM contribution stats
- Check current Apple Developer Account pricing (£99 is approximate)
- Check current Hetzner CAX11 pricing
- Confirm State of the Map dates and location for the year of submission
- Review any changes to the EWG application format for the year of submission
