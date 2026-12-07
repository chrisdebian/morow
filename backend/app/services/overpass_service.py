"""Server-side Overpass proxy for PRoW-candidate way data.

Moved server-side 2026-09-14 in response to a real reliability bug (see
roadmap "Critical — Known Bugs"): the Flutter client used to POST this
exact query straight to the public overpass-api.de from the phone, once
per map pan, with no shared connection or caching — a plausible cause of
the frequent "Couldn't load path data" failures Chris reported.
Classification (confirmed/candidate, designation mapping) stays entirely
client-side in ProwService — this module is a pure proxy, forwarding
Overpass's own JSON response unchanged, so there's no parsing logic
duplicated between Python and Dart to keep in sync.

Retry/backoff and a short-lived cache added 2026-09-21 — scoped as "room
for future work" when this was first built, picked up after Chris kept
seeing timeout/retry messages in real use. Overpass is a shared, rate-
limited community resource that fails transiently; retrying server-side
means the client's own retry banner (a manual tap) is only ever seen for
a genuinely sustained outage, not a single slow response. The cache is a
plain in-process dict, not shared across the deployment's 2 uvicorn
workers — a real limitation, not a full fix, but still cuts duplicate
Overpass hits (e.g. a client retry after a dropped connection reusing the
exact same bbox) roughly in half on average.

Fallback server, time budget and stale cache added 2026-10-24 (roadmap
"Couldn't load path data" entry, 2026-10-17): overpass-api.de was at
capacity, answering in 32–35 s when it answered at all, while nginx cut
every request at 30 s. Now a busy primary falls through to a second public
server, every attempt fits inside one overall deadline below nginx's
limit, and when every server fails the last good answer for the same area
(up to a day old) is served instead of an error. PRoW tagging changes
slowly, so a day-old answer is far more useful to a walker than a banner.

Grid snapping and a database cache added 2026-10-26: the 10-24 cache was
keyed on the exact box around the phone's position, so moving a few metres
made a new key and the stale fallback almost never had anything to serve
(34 of 51 requests failed in the 24 hours to 10-26). Requests are now
snapped to a fixed grid, so nearby requests share one answer, and answers
are kept in Postgres (overpass_cache), surviving restarts and shared by
both workers. The database is best-effort: if it fails, requests still go
to Overpass as before.
"""

import json
import logging
import math
import time

import httpx
from fastapi import HTTPException, status

from ..config import get_settings
from ..database import get_pool
from .osm_ways_service import answer_from_table

logger = logging.getLogger(__name__)

# `footway` is the OSM-standard tag for a paved pedestrian path; `footpath`
# is a rare non-standard synonym — same highway-type list as the client's
# former direct query (see git history of lib/prow/prow_service.dart).
_HIGHWAY_TYPES = r"^(footway|footpath|bridleway|cycleway)$"

# PRoW/highway tagging on OSM doesn't change minute-to-minute, so a short
# cache is safe — long enough to absorb a retry storm or a user panning
# back over the same spot, short enough that a real edit shows up the same
# session.
_CACHE_FRESH_SECONDS = 900  # 15 minutes: served without asking Overpass
# Only served when every server has failed — see module docstring.
_CACHE_STALE_SECONDS = 7 * 86400  # 7 days
# A hard cap: each response can be a few hundred KB, and each uvicorn
# worker holds its own copy. The database below is the long-term store.
_CACHE_MAX_ENTRIES = 100
# Kept small: the server's disk has had little headroom (see the
# 2026-09-21 disk-full incident). Oldest rows are dropped first.
_DB_MAX_ROWS = 300

# Grid step for snapping request boxes, in degrees (about 550 m north-south,
# 350 m east-west in Britain). The app asks for a box about 0.036 degrees
# across; snapped, it becomes 0.05 degrees, so each answer covers a bit
# more ground than asked for, and every request whose centre falls in the
# same grid cell shares it.
_GRID_DEGREES = 0.005

# The whole request has to finish inside nginx's proxy_read_timeout (60 s,
# deploy/morow-api.nginx.conf) with room to spare, and each attempt gets
# its own limit so one slow server can't use up the whole budget.
_TOTAL_BUDGET_SECONDS = 55.0
_ATTEMPT_TIMEOUT_SECONDS = 25.0
# Not worth starting an attempt that has less time than this left.
_MIN_ATTEMPT_SECONDS = 3.0

# Insertion-ordered, oldest first: a refresh deletes then re-inserts, so the
# front of the dict is always the least recently fetched entry.
_cache: dict[tuple[int, int, int, int], tuple[float, dict]] = {}


def _snap_bbox(
    min_lon: float, min_lat: float, max_lon: float, max_lat: float
) -> tuple[tuple[int, int, int, int], tuple[float, float, float, float]]:
    """Snaps a request box to the grid, returning (cache key, snapped box).

    The centre moves to the nearest grid point (at most half a step), and
    each half-width grows by half a step and rounds up to whole steps, so
    the snapped box always contains the requested one.
    """
    g = _GRID_DEGREES
    centre_x = round((min_lon + max_lon) / 2 / g)
    centre_y = round((min_lat + max_lat) / 2 / g)
    # The small tolerance stops float noise (0.0230000001 / 0.005) adding a
    # whole extra step.
    half_x = math.ceil(((max_lon - min_lon) / 2 + g / 2) / g - 1e-9)
    half_y = math.ceil(((max_lat - min_lat) / 2 + g / 2) / g - 1e-9)
    snapped = (
        round((centre_x - half_x) * g, 6),
        round((centre_y - half_y) * g, 6),
        round((centre_x + half_x) * g, 6),
        round((centre_y + half_y) * g, 6),
    )
    return (centre_x, centre_y, half_x, half_y), snapped


def _cell_id(key: tuple[int, int, int, int]) -> str:
    return ":".join(str(part) for part in key)


async def _db_load(key: tuple[int, int, int, int]) -> tuple[float, dict] | None:
    """Returns (age in seconds, body) for [key] from the database, or None."""
    try:
        pool = await get_pool()
        row = await pool.fetchrow(
            "SELECT extract(epoch FROM now() - fetched_at) AS age, "
            "body::text AS body FROM overpass_cache WHERE cell = $1",
            _cell_id(key),
        )
    except Exception as exc:  # best-effort: never fail a request over this
        logger.warning("Overpass cache read failed: %r", exc)
        return None
    if row is None:
        return None
    return float(row["age"]), json.loads(row["body"])


async def _db_store(key: tuple[int, int, int, int], body: dict) -> None:
    """Saves [body] for [key], then trims expired and surplus rows."""
    try:
        pool = await get_pool()
        await pool.execute(
            "INSERT INTO overpass_cache (cell, fetched_at, body) "
            "VALUES ($1, now(), $2::jsonb) "
            "ON CONFLICT (cell) DO UPDATE "
            "SET fetched_at = excluded.fetched_at, body = excluded.body",
            _cell_id(key),
            json.dumps(body),
        )
        await pool.execute(
            "DELETE FROM overpass_cache "
            "WHERE fetched_at < now() - make_interval(secs => $1) "
            "OR cell IN (SELECT cell FROM overpass_cache "
            "ORDER BY fetched_at DESC OFFSET $2)",
            float(_CACHE_STALE_SECONDS),
            _DB_MAX_ROWS,
        )
    except Exception as exc:  # best-effort: never fail a request over this
        logger.warning("Overpass cache write failed: %r", exc)


def _store_in_cache(key: tuple[int, int, int, int], now: float, body: dict) -> None:
    _cache.pop(key, None)
    _cache[key] = (now, body)
    expired = [
        k
        for k, (fetched_at, _) in _cache.items()
        if now - fetched_at >= _CACHE_STALE_SECONDS
    ]
    for k in expired:
        del _cache[k]
    while len(_cache) > _CACHE_MAX_ENTRIES:
        del _cache[next(iter(_cache))]


def _build_query(min_lon: float, min_lat: float, max_lon: float, max_lat: float) -> str:
    bbox = f"{min_lat},{min_lon},{max_lat},{max_lon}"
    return (
        "[out:json][timeout:25];\n"
        "(\n"
        f'  way["designation"="public_footpath"]({bbox});\n'
        f'  way["designation"="public_bridleway"]({bbox});\n'
        f'  way["designation"="byway_open_to_all_traffic"]({bbox});\n'
        f'  way["designation"="restricted_byway"]({bbox});\n'
        f'  way["designation"="public_cycleway"]({bbox});\n'
        f'  way["prow_ref"]({bbox});\n'
        f'  way["highway"~"{_HIGHWAY_TYPES}"]({bbox});\n'
        ");\n"
        "out geom;\n"
    )


async def fetch_prow_ways(
    min_lon: float, min_lat: float, max_lon: float, max_lat: float
) -> dict:
    """Queries Overpass for PRoW-candidate ways in the given bounding box.

    Returns Overpass's raw JSON response body unchanged — the client's
    ProwService does its own classification from this same shape, exactly
    as it did when talking to Overpass directly. The box is snapped to the
    grid first (see _snap_bbox), so the answer covers a little more than
    asked. Serves a fresh cached response (memory, then database) when
    there is one; otherwise tries the primary server, then the fallback,
    within one overall time budget. If both fail, serves a stale cached
    response for the same grid cell when there is one, and only then gives
    up with a 502.
    """
    now = time.monotonic()
    cache_key, snapped = _snap_bbox(min_lon, min_lat, max_lon, max_lat)
    cached = _cache.get(cache_key)
    if cached is None:
        from_db = await _db_load(cache_key)
        if from_db is not None:
            age, body = from_db
            _store_in_cache(cache_key, now - age, body)
            cached = _cache.get(cache_key)
    if cached is not None and now - cached[0] < _CACHE_FRESH_SECONDS:
        logger.info("prow-ways source=cache")
        return cached[1]

    # Inside Great Britain, answer from our own copy of the paths (option B);
    # Overpass only outside it, or before the first load. See
    # services/osm_ways_service.py.
    from_table = await answer_from_table(*snapped)
    if from_table is not None:
        logger.info("prow-ways source=table ways=%d", len(from_table["elements"]))
        _store_in_cache(cache_key, time.monotonic(), from_table)
        return from_table

    settings = get_settings()
    query = _build_query(*snapped)
    deadline = now + _TOTAL_BUDGET_SECONDS

    last_exc: Exception | None = None
    for url in (settings.overpass_url, settings.overpass_fallback_url):
        remaining = deadline - time.monotonic()
        if remaining < _MIN_ATTEMPT_SECONDS:
            break
        try:
            async with httpx.AsyncClient(
                timeout=min(_ATTEMPT_TIMEOUT_SECONDS, remaining)
            ) as client:
                response = await client.post(
                    url,
                    headers={
                        "User-Agent": "MOROW/0.4 (github.com/chrisdebian/morow)",
                        "Content-Type": "application/x-www-form-urlencoded",
                    },
                    content=query,
                )
        except httpx.RequestError as exc:
            logger.warning("Overpass request to %s failed: %r", url, exc)
            last_exc = exc
            continue

        if response.status_code == 200:
            body = response.json()
            _store_in_cache(cache_key, time.monotonic(), body)
            await _db_store(cache_key, body)
            logger.info("prow-ways source=overpass url=%s", url)
            return body
        logger.warning("Overpass server %s returned %s", url, response.status_code)
        last_exc = HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY, detail="overpass_error"
        )

    cached = _cache.get(cache_key) or cached
    if cached is not None and time.monotonic() - cached[0] < _CACHE_STALE_SECONDS:
        logger.warning(
            "prow-ways source=stale: all Overpass servers failed; "
            "serving a stale cached response"
        )
        return cached[1]

    if isinstance(last_exc, HTTPException):
        raise last_exc
    raise HTTPException(
        status_code=status.HTTP_502_BAD_GATEWAY,
        detail="overpass_unreachable",
    ) from last_exc
