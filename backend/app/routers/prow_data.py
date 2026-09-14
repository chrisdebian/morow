from fastapi import APIRouter, HTTPException, status

from ..services.overpass_service import fetch_prow_ways

router = APIRouter(tags=["prow_data"])


@router.get("/prow-ways")
async def get_prow_ways(
    min_lon: float,
    min_lat: float,
    max_lon: float,
    max_lat: float,
) -> dict:
    """Proxies a PRoW-candidate Overpass query server-side.

    Real fix for a genuine reliability bug (see roadmap "Critical — Known
    Bugs"): the client used to POST this query straight to the public
    overpass-api.de from the phone on every map pan, with no shared
    connection or caching. Routing it through our own backend gives one
    shared connection instead of one per client, and a place to add
    caching/rate-limiting/backoff or switch Overpass mirrors later without
    an app release.

    No authentication required, matching /council-ways: this proxies
    public OSM data, not personal data. Returns Overpass's raw JSON
    response unchanged — see services/overpass_service.py.
    """
    if min_lon > max_lon or min_lat > max_lat:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="min_lon/min_lat must not exceed max_lon/max_lat",
        )

    return await fetch_prow_ways(min_lon, min_lat, max_lon, max_lat)
