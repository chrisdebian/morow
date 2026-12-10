# Design: serve paths from our own database (Overpass option B)

Status: **agreed by Chris, 2026-11-05.** Steps 1–3 done 2026-11-13 (migration `0005_osm_ways`; `backend/scripts/build_osm_ways_dump.py`; `/prow-ways` reads the table). Step 4 done 2026-11-30 (`backend/scripts/refresh_osm_ways.sh`; the extract date is the table's comment). **Step 5 done 2026-12-02** (first load, figures below). **Step 6 first check 2026-12-03:** no failures (below). Source logging deployed 2026-12-03. **Step 6 second check 2026-12-10:** 3–9 Dec, 192 `/prow-ways` answers, all 200: 104 table, 88 cache, 0 Overpass, 0 stale, no errors (about 12 clients).

## Why

The map's paths come from public Overpass servers, which are often overloaded. Between the
26 and 27 October, 28 of 51 `/prow-ways` requests failed (a small sample, mostly one 6-minute
burst from one phone), and a cache can't answer for a place
nobody has asked about before. Keeping our own copy of the paths removes that dependency.

## What we know

Measured 2026-11-04, with the Great Britain extract of 2026-11-03. Disk rechecked 2026-11-05.

| Fact | Figure |
|---|---|
| Server disk free today | 6.0 GB of 9.7 GB |
| Paths the app asks for today | 2,252,945 ways |
| Table with its indexes | 1,145 MB |
| Compressed dump to upload | 182 MB |
| Filtering on the UM700 | 10 minutes, 4.3 GB RAM |
| Answer for a Corsham-sized box, with the right index | 10 ms |
| Central London box | 19,504 ways, 3.8 MB, 1.4 s |

**Disk:** 4.85 GB free once loaded, and about 3.5 GB free at the peak of a refresh (old copy, new
copy and the uploaded dump). That leaves plenty of room, before allowing for the database's
write-ahead log (WAL), which caused the 2026-09-21 disk-full incident. The first load has to
measure it.

## Design

### 1. Table

A new table, `osm_ways` (added by a migration):

- `osm_way_id` (primary key), `tags`, `geometry`, and the box around the way
  (`min_lon`, `min_lat`, `max_lon`, `max_lat`);
- a GiST index on `box(point(min_lon, min_lat), point(max_lon, max_lat))`. A plain index was
  not used in the measurement (1.1 s against 10 ms). PostGIS is not needed.

The throwaway measuring scripts weren't kept, so step 2 must confirm that this exact layout
still comes to about 1.15 GB. **Step 2 (2026-11-13, extract of 2026-11-12): 2,258,248 ways, 1,330 MB with
indexes, dump 177 MB, 7 min 22 s, 4.2 GB RAM.** Larger than measured because `geometry` holds
Overpass's `{lat, lon}` objects (752 MB). Disk: about 4.7 GB free once loaded, about 3.2 GB at the
peak of a refresh, before WAL.

### 2. What goes in it

Exactly what the Overpass query asks for today: the five `designation` values, `prow_ref`, and
`highway` = footway, footpath, bridleway or cycleway (Chris, 2026-11-04).

### 3. Answering a request

`/prow-ways` keeps its address and its answer format (`elements`, each with `type`, `id`, `tags`
and `geometry`), so **no app update is needed**.

1. Snap the box to the grid, as now.
2. If the box is inside the imported area and the table has data, answer from the table. No
   paths found is then a real answer, not a failure.
3. Otherwise use today's Overpass route, with its cache.

The imported area is Great Britain. Northern Ireland and anywhere else outside it stay on
Overpass, using a rough boundary of a few rectangles.

The database builds the JSON itself, so the 1 GB server doesn't hold thousands of Python objects
for a dense box. The existing 15-minute memory cache stays in front of it.

### 4. Dense areas

Central London's answer is the same size Overpass already sends today, so this isn't a new
load. A safety limit of **25,000 ways** per answer guards against something unexpected. If it's
reached, ways with PRoW tags come first, and the server logs it. Nothing should reach it in
normal use, because silently missing paths would be a bug.

### 5. Refreshing

1. On the UM700, in the daytime: download the extract, filter it, build a dump (`osm_ways_new`).
2. Upload the 182 MB dump. The 1 GB server does no filtering.
3. On the server: refuse to start with under 3 GB free. Load into `osm_ways_new`, build the
   index, then `ANALYZE`.
4. In one transaction, rename the new table into place, so users see no gap.
5. Drop the old table, delete the dump, and record the extract's date.

If any step fails, the old table carries on serving and the leftovers are removed.

The table doesn't need backing up, because it can be rebuilt from the extract. Any database
backup should leave it out.

### 6. Watching it

- The digest already warns under 500 MB free.
- Add a warning if the extract's date is more than 45 days old.
- Count answers by source (table, Overpass, stale, failed) in the logs, to recheck the failure rate.

## Steps

Each is small and tested separately.

1. Migration: the empty table and index. An empty table changes nothing for users.
2. UM700 script: filter and dump. Confirm the size.
3. `/prow-ways` reads the table first, with tests against a throwaway Postgres, including the
   boundary, the limit, and an answer the app's parser accepts.
4. Refresh script for the server, tried on the local dev database.
5. Deploy, then first load, in the daytime with Chris's OK. Measure the time, WAL and disk.
   **Done 2026-12-02** (deploy `7b17680`; extract 2026-12-01T20:58Z): 0 → 2,267,764 ways; load + index 74 s,
   analyze 3 s, swap 5 s; table 1,336 MB; WAL written about 1,216 MB; free disk 5,909 MB before, 4,623 MB after.
   UM700 build: 8 min 38 s, 4.2 GB RAM, dump 178 MB. Server Postgres 15.20. Spot checks straight after
   (uncached boxes: Corsham, South Wales, Poole): 0.13–0.33 s, all 200.
6. Recheck the failure rate after a day of logs. Then decide on the Walk Wheel Cycle Trust outreach.
   **First check 2026-12-03** (journal since the step 5 restart, 2026-12-02 13:29 UTC): 33 `/prow-ways`
   requests, 31 answered 200, 0 Overpass failures or error replies, 0 stale answers (before option B:
   28 of 51 failed). The 2 × 404 were our own step 5 spot checks (13:37, URL without `/api/v1`). All
   phone requests came from one address (Chris's Pixel), so the sample is small. **Found:** the
   `source=table` line never reached the journal (uvicorn's `--log-level` covers only its own loggers),
   and cache and Overpass answers logged nothing. Fixed 2026-12-03: `app.main` sets our loggers to INFO,
   and every answer logs `prow-ways source=table|cache|overpass|stale`. Deployed 2026-12-03 (`source=table` lines
   seen). **Next:** second check ~2026-12-10 (count each source); then the Walk Wheel Cycle Trust decision.

Separate from this: debounce the app's requests while the map is moving.

## Not measured yet

- ~~How long the load and index build take on the server~~ 74 s + 3 s analyze + 5 s swap (2026-12-02).
- ~~How much WAL the load writes~~ about 1,216 MB (2026-12-02); the server's `max_wal_size` still not checked.
- Speed of the dense-area answer when built by the database.
- Whether the Isle of Man and other islands are in the extract, which affects the boundary.

## Decisions (Chris, 2026-11-05)

1. **Refresh monthly**, run by hand from a script at first. An edit made in OSM can take up to a
   month to appear on the map.
2. **No Overpass inside Great Britain.** The table is the only source there, so an empty moor
   gets a real "no paths" answer instead of an error. Overpass is used only outside it.
3. **A safety limit of 25,000 ways per answer**, with PRoW-tagged ways first, logged if reached.
