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
"""

import asyncio
import time

import httpx
from fastapi import HTTPException, status

from ..config import get_settings

# `footway` is the OSM-standard tag for a paved pedestrian path; `footpath`
# is a rare non-standard synonym — same highway-type list as the client's
# former direct query (see git history of lib/prow/prow_service.dart).
_HIGHWAY_TYPES = r"^(footway|footpath|bridleway|cycleway)$"

# PRoW/highway tagging on OSM doesn't change minute-to-minute, so a short
# cache is safe — long enough to absorb a retry storm or a user panning
# back over the same spot, short enough that a real edit shows up the same
# session.
_CACHE_TTL_SECONDS = 900  # 15 minutes
_CACHE_MAX_ENTRIES = 500  # prune opportunistically past this, not a hard cap

# One retry is enough to ride out Overpass's own transient blips (429s,
# dropped connections under load) without compounding the client's own
# 30s-ish patience into a multi-minute wait on a genuine outage.
_MAX_ATTEMPTS = 2
_RETRY_BACKOFF_SECONDS = 1.5

_cache: dict[tuple[float, float, float, float], tuple[float, dict]] = {}


def _prune_expired_cache_entries(now: float) -> None:
    if len(_cache) <= _CACHE_MAX_ENTRIES:
        return
    expired = [key for key, (expires_at, _) in _cache.items() if expires_at <= now]
    for key in expired:
        del _cache[key]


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
    as it did when talking to Overpass directly. Serves a cached response
    when one exists and hasn't expired; otherwise fetches fresh, retrying
    once on a transient failure before giving up.
    """
    now = time.monotonic()
    cache_key = (
        round(min_lon, 5),
        round(min_lat, 5),
        round(max_lon, 5),
        round(max_lat, 5),
    )
    cached = _cache.get(cache_key)
    if cached is not None:
        expires_at, response_body = cached
        if expires_at > now:
            return response_body
        del _cache[cache_key]

    settings = get_settings()
    query = _build_query(min_lon, min_lat, max_lon, max_lat)

    last_exc: Exception | None = None
    for attempt in range(1, _MAX_ATTEMPTS + 1):
        try:
            async with httpx.AsyncClient(timeout=30.0) as client:
                response = await client.post(
                    settings.overpass_url,
                    headers={
                        "User-Agent": "MOROW/0.4 (codeberg.org/morow/morow)",
                        "Content-Type": "application/x-www-form-urlencoded",
                    },
                    content=query,
                )
        except httpx.RequestError as exc:
            last_exc = exc
        else:
            if response.status_code == 200:
                body = response.json()
                _prune_expired_cache_entries(now)
                _cache[cache_key] = (now + _CACHE_TTL_SECONDS, body)
                return body
            last_exc = HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY, detail="overpass_error"
            )

        if attempt < _MAX_ATTEMPTS:
            await asyncio.sleep(_RETRY_BACKOFF_SECONDS)

    if isinstance(last_exc, HTTPException):
        raise last_exc
    raise HTTPException(
        status_code=status.HTTP_502_BAD_GATEWAY,
        detail="overpass_unreachable",
    ) from last_exc
