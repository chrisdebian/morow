# Plan: import a walk from a GPX file

Written 2026-11-03. Roadmap: Priority Order item 9 (and its Parking Lot entry).
Status: **plan agreed 2026-11-03 — no code yet.** Decisions are at the end.

## Why

Experienced walkers already record their walks with another app (MapMyWalk, OS Maps,
Strava and so on) and won't run a second app at the same time. Andy Fellows, footpath
officer at Taf Ely Ramblers, said exactly this on 3 November. If MOROW can take a GPX file
from any app, their walks — including past ones — can still count towards the "needs a
visit" signal and their walk history, without changing how they walk. Andy could become
a tester.

## Must have (Chris, 2026-11-03)

**The user can delete an imported walk whenever they want, and it is then gone from the
map.** A file imported by mistake must never be stuck there for good.

## What the code does today (checked 2026-11-03)

These facts shape the plan:

1. **Deleting a walk does not undo its effect on the map.** `WalkRepository.deleteWalk()`
   removes the walk and its points, but not the paths it marked as walked:
   - the phone's `walked_ways` table stores only way IDs, with no link to the walk that
     walked them, so there is nothing to remove by walk;
   - MOROW's server keeps its own record (`POST /api/v1/walks` adds the walk, its ways and
     its points, and raises each way's walk count), and has **no way to delete a walk**;
   - the map shows the union of both, so a deleted walk's paths stay marked.

   This already affects recorded walks, not just imports. It has to be fixed first.
2. **Paths are only marked as walked after a successful OSM upload.** In
   `map_screen.dart`, way matching runs after `uploadTrace()` returns a trace ID. An import
   that isn't uploaded to OSM would never mark anything.
3. **Matching uses the paths loaded around the map's current view** (`_prowWays`). An
   imported walk from somewhere else needs the paths around *its own* route instead.
4. **The retry scan uploads every walk that is pending, failed or stuck uploading.** An
   imported walk saved with the default status would be uploaded to OSM automatically.
5. **Useful pieces already exist:** `saf_util` (already used for backups) has `pickFile()`;
   the `xml` package is already in `pubspec.lock` (it would become a direct dependency);
   the server already accepts a walk with no OSM trace ID (`osm_trace_id` is optional);
   MOROW's OSM login already has the `write_gpx` permission, which also allows deleting
   your own trace (`DELETE /api/0.6/gpx/{id}`).

## Steps

Each step is one small, separately tested change.

### Step 1 — Deleting a walk removes it from the map (needed first; helps recorded walks too)

**Code done 2026-11-05, not yet released.** Needs the backend deployed.

- Phone: link walked paths to the walk that walked them (a database upgrade, version 4 → 5:
  a table of walk ID + way ID). Deleting a walk removes its links; a path stays marked
  only if another walk also covered it.
- Server: add `DELETE /api/v1/walks/{walk_id}`, which removes the walk, its ways and its
  points, and lowers each way's walk count. Only the walk's owner can delete it.
- The phone calls it when a walk is deleted (and retries later if there's no signal).
- Paths marked before this change have no walk link, so deleting an *old* walk can't
  unmark them. See decision 5.

### Step 2 — Offer to delete the OSM trace too

**Code done 2026-11-15, not yet released.** Tick box starts unticked (Chris); if OSM
removal fails, the walk is still deleted and a message says to remove the trace on the
OSM website (no background retry, Chris).

- When deleting a walk that was uploaded to OSM, the confirm dialog offers "Also remove it
  from OpenStreetMap" (calls `DELETE /api/0.6/gpx/{id}` with the walk's `osmTraceId`).
- Today's dialog says the OSM trace stays put; the wording changes to match.

### Step 3 — Read a GPX file (pure Dart, no screens) — done 2026-11-24

- A `GpxReader` that turns a GPX file into points, with times where the file has them,
  using the `xml` package.
- Reads tracks (`<trk>` / `<trkseg>` / `<trkpt>`). Times are optional (MapMyWalk files
  have none). See decision 1.
- Rejects, with a plain message, files that aren't GPX and files with no track points.
- Tests use small sample files, and later Andy's real ones.

### Step 4 — Import screen — done 2026-11-24

- A new "Import a walk (GPX file)" entry (in Activity, next to the history list).
- Pick a file → show a preview: date, start time, distance, duration and the route on a
  small map → choose the activity type → **Import**.
- If the file has no times, the preview asks "This file has no date. When did you walk
  it?" The date is required; start time and duration are left blank. The walk is labelled
  "Imported, date entered by you" (decision 1).
- The walk is saved with a new **source** field (`recorded` / `imported`), shown as
  "Imported" in the history list, dated from the file (not the day of import).
- It is saved with a new status that means "not for OSM", so the retry scan never uploads
  it (fact 4).
- Refuse a duplicate: the same file imported twice (compare a file fingerprint), or a walk
  at the same time as one already in MOROW.

### Step 5 — Imported walks mark paths as walked ✔ 2026-11-28

- Fetch the paths around the imported route's area, match them (`WayMatcher`), save them
  linked to the walk (step 1), and send the walk to MOROW's server with no OSM trace ID.
- Separate the "mark paths as walked" step from the OSM upload for imports (fact 2).
  Recorded walks keep today's order.

### Step 6 — Optional: upload an imported walk to OSM

- Off by default. Offered per walk ("Upload this walk to OpenStreetMap"), with a note that
  it may already be there if the other app uploaded it, and duplicates aren't helpful.
- Could be left out of the first release entirely. See decision 3.

### Step 7 — Test with Andy, then release

- Check Andy's sample files (once he sends them) in the tests and on the Pixel 10.
- CHANGELOG, What's Changed entry, release, then let Andy know.

## Decisions (Chris, 2026-11-03)

This feature imports **past walks** recorded in another app (what Andy asked for), not
planned routes. A planned-route feature (show a route you want to walk on the map) was
discussed and not chosen.

1. **Files with no times are accepted; the user must enter the walk's date** (changed
   2026-11-08, Chris; was "refused"). Andy Fellows confirmed 11-08 that MapMyWalk can't
   save dates or times, so refusing would shut out every MapMyWalk user. The date matters
   most for evidence; the walk is labelled "Imported, date entered by you" so it's never
   mistaken for a GPS-dated walk. Open question to Andy: are his `route…` files walks he
   did, or planned routes?
2. **Imported walks earn points and mark paths as walked**, the same as recorded walks,
   but are marked as imported on the server so stats can tell them apart.
3. **No OSM upload for imports in the first release** — step 6 is left for later.
4. **Any date** is allowed.
5. **Paths marked before step 1** can't be unmarked by deleting an old walk: accepted for
   now (a "Reset my walked paths" button only if someone needs it).
6. **Step 1 is released on its own first**, since it also fixes recorded walks.

Step 1 released in v0.8.26 (2026-11-10; backend deployed 2026-11-06). Step 2 released
in v0.8.27 (2026-11-17). Step 3 done 2026-11-24 (`lib/walk/gpx_reader.dart`; a
file counts as having times only if every point has one; route-only files are refused
with their own message). Step 4 in three commits: 4a data (source, date-entered flag,
file fingerprint, `notForOsm` status; phone database v6) done 2026-11-24; 4b import logic (`lib/walk/gpx_importer.dart`:
builds the walk, refuses the same file twice or a walk overlapping one already in
MOROW; walks with an entered date never count as overlapping) done 2026-11-24; 4c the
screen (`lib/walk/gpx_import_screen.dart`, opened from the import button in Activity
history; imported walks labelled there) done 2026-11-24. Pixel-tested 2026-11-24.
**Step 5 done 2026-11-28** (code; not Pixel-tested yet): `WalkedPathsMarker` (`b6bb06a`)
split out of the OSM upload; `RoutePathFetcher` (`967b49f`) fetches the paths along the
whole route (overlapping boxes, at most 50, null if any fails); imports mark their paths in
the background after saving (`5c99c24`); import screen wording (`600324c`). Server
(`2558ba8`): paths take the walk's own date, not its arrival time, so an old import
doesn't look walked today (Chris chose this, option A; deployed 2026-11-28). If a fetch fails (no signal), the
import stays but marks nothing; no retry yet (roadmap Priority item 10). Next: Pixel test
of step 5 (debug build + local backend), then release (step 7; step 6 left for later).

**Found in the Pixel test (2026-11-24):** planned routes downloaded from sites such as
AllTrails or Outdooractive are often tracks with no times, exactly like a MapMyWalk walk,
so MOROW can't tell them apart; asking "When did you walk it?" is the only safeguard.
Andy's two sample files are named "6.13mi Walk" and "7.49mi Walk", so they look like
walks he did. Step 5 must also update the import screen's wording ("Imported walks stay
on this phone"), since imports will then be sent to MOROW's server.
