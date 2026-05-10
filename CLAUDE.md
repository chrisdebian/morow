# CLAUDE.md

This file provides guidance to Claude Code when working with code in this repository.

## Project Overview

**MOROW** (Maintaining Our Rights of Way) is an open source, cross-platform mobile app to explore,
log, preserve, and promote Public Rights of Way (PRoW) across the UK — with gamification, OSM
integration, and accessibility in mind.

- **Licence**: GPLv3
- **Language throughout**: British English
- **Current phase**: Phase 0 — Requirements & Planning (no code yet)
- **Primary repo**: Codeberg (`codeberg.org/morow/morow`, private)
- **Version**: 0.1 (pre-code)

## Current Status

The project is in Phase 0: gathering requirements and planning architecture. No application code
exists yet. Tech stack is not yet decided (Flutter is the leading candidate for cross-platform
Android + iOS). Do not introduce code, dependencies, or architecture decisions until Phase 1.

Key decisions already settled — see `roadmap_and_todo_list.md`:
- Licence: GPLv3
- Primary data source: OpenStreetMap (`designation=public_footpath`, `prow_ref=*`)
- Authentication: OSM OAuth 2.0
- Platform target: Android + iOS cross-platform
- Geography: UK initially; designed to expand
- Core scoring principle: more points for lesser-walked / first-walked paths

Key decisions still open — see roadmap:
- Tech stack (Flutter confirmed as leading candidate; not yet locked)
- Backend / hosting approach (required for gamification league tables)
- App icon and visual identity

## Development Rules

- Requirements before architecture — no technology locked until the requirement it serves is clear
- One decision at a time — do not open multiple architecture questions in a single session
- Preserve British English throughout all user-visible text and documentation
- Open source dependencies always preferred; proprietary only where no viable alternative exists
- Accessibility is not a phase — wheelchair users, cyclists, horse riders are equal citizens in the
  vision even though v1 serves walkers

## Repository Layout (Phase 0)

```
CLAUDE.md                   — this file
LICENCE                     — GPLv3
README.md                   — project summary
REQUIREMENTS.md             — gathered requirements (evolving)
requirements.md             — original informal notes (will be merged into REQUIREMENTS.md)
roadmap_and_todo_list.md    — phased plan and to-do list
```

## Branding

- App name: **MOROW** — always all-capitals (it is an abbreviation); exception: URL path
  components only (e.g. `codeberg.org/morow/morow`)
- Leading icon candidate: yellow waymarker arrow (UK PRoW symbol)
- No wordmark on the launcher icon — graphic alone carries the identity at small sizes
- Visual identity not yet finalised — consult roadmap before producing any icon or colour value

## Commit Style

Follow Conventional Commits (`feat:`, `fix:`, `docs:`, `chore:`, `refactor:`). Keep subject lines
under 72 characters. Body explains *why*, not *what*.
