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
"""

import httpx
from fastapi import HTTPException, status

from ..config import get_settings

# `footway` is the OSM-standard tag for a paved pedestrian path; `footpath`
# is a rare non-standard synonym — same highway-type list as the client's
# former direct query (see git history of lib/prow/prow_service.dart).
_HIGHWAY_TYPES = r"^(footway|footpath|bridleway|cycleway)$"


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
    as it did when talking to Overpass directly.
    """
    settings = get_settings()
    query = _build_query(min_lon, min_lat, max_lon, max_lat)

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
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="overpass_unreachable",
        ) from exc

    if response.status_code != 200:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="overpass_error",
        )

    return response.json()
