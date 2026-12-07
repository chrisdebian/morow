# CLAUDE.md

This file provides guidance to Claude Code when working with code in this repository.

## Project Overview

**MOROW** (Maintaining Our Rights of Way) is an open source, cross-platform mobile app to explore,
log, preserve, and promote Public Rights of Way (PRoW) across the UK — with gamification, OSM
integration, and accessibility in mind.

- **Licence**: GPLv3
- **Language throughout**: British English
- **Current phase**: Phase 1 — Flutter scaffold committed; gamification scoring implemented
- **Primary repo**: GitHub (`github.com/chrisdebian/morow`); moved from Codeberg in December 2026
- **Version**: 0.1 (pre-release)

## Current Status

Flutter scaffold committed; Phase 0 design decisions settled. See `roadmap_and_todo_list.md` for
the full plan.

Settled decisions:
- **Tech stack**: Flutter (Dart), Android-first; iOS extensible
- **Licence**: GPLv3
- **Primary data source**: OpenStreetMap (`designation=public_footpath`, `prow_ref=*`)
- **Authentication**: OSM OAuth 2.0
- **Platform target**: Android + iOS cross-platform
- **Scoring**: 1 pt / 100 m, multiplied by path rarity (3×/2×/1×)
- **Offline**: GPS always offline; tile + path cache at walk start (5 km radius)
- **OSM contribution**: GPX auto-upload baseline; Phase 4 adds prompted tasks

Still open:
- Monetisation model (Ko-fi — deferred)

Settled since last update:
- Privacy notice: `docs/privacy_notice.md` (UK GDPR, contact: cjhandrew@gmail.com)
- App icon and visual identity: `BRANDING.md` (waymarker arrow, four PRoW-colour dots)
- `flutter_map` OSM tile rendering: `lib/map/map_screen.dart`

## Development Rules

- Preserve British English throughout all user-visible text and documentation
- Open source dependencies always preferred; proprietary only where no viable alternative exists
- Accessibility is not a phase — wheelchair users, cyclists, horse riders are equal citizens in the
  vision even though v1 serves walkers
- **Tests are mandatory** — all contributions must pass `flutter test` locally before submission;
  new logic must have corresponding unit tests

## Build and Check Commands

```bash
# Before every commit — all four must pass:
dart format --set-exit-if-changed .
flutter analyze --fatal-infos
flutter test
flutter build apk --debug

# Run tests with coverage and check 75% threshold:
flutter test --coverage
python3 -c "
lf=lh=0
for l in open('coverage/lcov.info'):
    if l.startswith('LF:'): lf+=int(l.split(':')[1])
    elif l.startswith('LH:'): lh+=int(l.split(':')[1])
pct=lh/lf*100
print(f'{lh}/{lf} ({pct:.1f}%)')
import sys
sys.exit(0 if pct >= 75 else 1)
"
```

## Gotchas (learned the hard way)

- **Backend tests:** venv at `backend/.venv`; run `.venv/bin/python -m pytest tests/ -v` from
  `backend/`. `get_settings()` uses `lru_cache`, so set env vars in `conftest.py` before the app
  is imported.
- **Flutter is pinned** in `.flutter-version`; CI and release builds read it. Don't
  `flutter upgrade` the local SDK casually. Bump the file deliberately, test, commit.
- **Strange build failures: suspect the Gradle cache first.** Twice a corrupt cached jar caused
  them (xercesImpl 2026-09-13; Flutter's arm64 debug engine 2026-11-08, which made the debug APK
  crash at launch). Check the cached jar with `unzip -t`; delete the bad folder, run
  `./gradlew --stop`, `flutter clean`, rebuild.
- **Debug and release builds sit side by side on the phone**: debug is `org.morow.morow.debug`
  (`applicationIdSuffix`, since 2026-07-07), release is `org.morow.morow`. Install a debug build
  with no uninstall. **Never `adb uninstall org.morow.morow`** for a test: that removes the
  release app and wipes its walk history (happened 2026-11-24; backup restored). Each has its
  own walk history. Debug builds talk to the dev backend (`10.0.2.2:8000`), so path data
  won't load on the phone.
- **`adb shell run-as` only works on a debug build** (`run-as org.morow.morow.debug`), so a
  release install's on-device diagnostics can't be read that way.

## Repository Layout

```
CLAUDE.md                   — this file
BRANDING.md                 — icon concept, palette, tagline, adaptive icon spec
LICENCE                     — GPLv3
README.md                   — project summary
roadmap_and_todo_list.md    — phased plan and to-do list
pubspec.yaml                — Flutter dependencies
analysis_options.yaml       — very_good_analysis lint rules
lib/
  main.dart                 — app entry point (MorowApp → MapScreen)
  map/
    map_screen.dart         — FlutterMap with OSM tile rendering
  gamification/
    scoring.dart            — point scoring logic (pure Dart, no Flutter)
docs/
  privacy_notice.md         — UK GDPR privacy notice
test/
  widget_test.dart          — smoke test for MorowApp widget
  gamification/
    scoring_test.dart       — unit tests for scoring logic
android/                    — Android platform files
ios/                        — iOS platform files
```

## Branding

- App name: **MOROW** — always all-capitals (it is an abbreviation); exception: URL path
  components only (e.g. `github.com/chrisdebian/morow`)
- Leading icon candidate: yellow waymarker arrow (UK PRoW symbol)
- No wordmark on the launcher icon — graphic alone carries the identity at small sizes
- Visual identity not yet finalised — consult roadmap before producing any icon or colour value

## Commit Style

Follow Conventional Commits (`feat:`, `fix:`, `docs:`, `chore:`, `refactor:`). Keep subject lines
under 72 characters. Body explains *why*, not *what*.
