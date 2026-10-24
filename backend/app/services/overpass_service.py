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
"""

import logging
import time

import httpx
from fastapi import HTTPException, status

from ..config import get_settings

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
_CACHE_STALE_SECONDS = 86400  # 24 hours
# A hard cap now that entries live for a day: each response can be a few
# hundred KB, and each uvicorn worker holds its own copy of the cache.
_CACHE_MAX_ENTRIES = 200

# The whole request has to finish inside nginx's proxy_read_timeout (60 s,
# deploy/morow-api.nginx.conf) with room to spare, and each attempt gets
# its own limit so one slow server can't use up the whole budget.
_TOTAL_BUDGET_SECONDS = 55.0
_ATTEMPT_TIMEOUT_SECONDS = 25.0
# Not worth starting an attempt that has less time than this left.
_MIN_ATTEMPT_SECONDS = 3.0

# Insertion-ordered, oldest first: a refresh deletes then re-inserts, so the
# front of the dict is always the least recently fetched entry.
_cache: dict[tuple[float, float, float, float], tuple[float, dict]] = {}


def _store_in_cache(
    key: tuple[float, float, float, float], now: float, body: dict
) -> None:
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
    as it did when talking to Overpass directly. Serves a fresh cached
    response when there is one; otherwise tries the primary server, then
    the fallback, within one overall time budget. If both fail, serves a
    stale cached response for the same area when there is one, and only
    then gives up with a 502.
    """
    now = time.monotonic()
    cache_key = (
        round(min_lon, 5),
        round(min_lat, 5),
        round(max_lon, 5),
        round(max_lat, 5),
    )
    cached = _cache.get(cache_key)
    if cached is not None and now - cached[0] < _CACHE_FRESH_SECONDS:
        return cached[1]

    settings = get_settings()
    query = _build_query(min_lon, min_lat, max_lon, max_lat)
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
                        "User-Agent": "MOROW/0.4 (codeberg.org/morow/morow)",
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
            return body
        logger.warning("Overpass server %s returned %s", url, response.status_code)
        last_exc = HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY, detail="overpass_error"
        )

    cached = _cache.get(cache_key)
    if cached is not None and time.monotonic() - cached[0] < _CACHE_STALE_SECONDS:
        logger.warning("All Overpass servers failed; serving a stale cached response")
        return cached[1]

    if isinstance(last_exc, HTTPException):
        raise last_exc
    raise HTTPException(
        status_code=status.HTTP_502_BAD_GATEWAY,
        detail="overpass_unreachable",
    ) from last_exc
