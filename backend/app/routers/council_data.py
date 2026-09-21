import json

import asyncpg
from fastapi import APIRouter, Depends, HTTPException, status

from ..database import get_pool
from ..models.schemas import (
    CouncilAuthoritiesResponse,
    CouncilAuthoritySummary,
    CouncilWay,
    CouncilWaysByAuthorityResponse,
    CouncilWaysResponse,
)

router = APIRouter(tags=["council_data"])


@router.get("/council-ways", response_model=CouncilWaysResponse)
async def get_council_ways(
    min_lon: float,
    min_lat: float,
    max_lon: float,
    max_lat: float,
    pool: asyncpg.Pool = Depends(get_pool),
) -> CouncilWaysResponse:
    """Return council-sourced PRoW ways overlapping the given bounding box.

    Vertical slice — Wiltshire only for now (see scripts/ingest_wiltshire.py).
    No authentication required, matching /stats: this is licensed open data
    for public reuse, not personal data.

    This is a *supplementary* data source to OpenStreetMap, not a
    replacement — the client is responsible for cross-referencing against
    OSM data and only surfacing genuine gaps, per the MOROW roadmap's
    augmentation-layer design (council data highlights what OSM is missing,
    it doesn't override what OSM already has correct).
    """
    if min_lon > max_lon or min_lat > max_lat:
        raise HTTPException(
            status_code=status.HTTP_422_UNPROCESSABLE_CONTENT,
            detail="min_lon/min_lat must not exceed max_lon/max_lat",
        )

    async with pool.acquire() as conn:
        rows = await conn.fetch(
            """
            SELECT council, prow_ref, designation, geometry_json, attribution
            FROM council_ways
            WHERE bbox_min_lon <= $3 AND bbox_max_lon >= $1
              AND bbox_min_lat <= $4 AND bbox_max_lat >= $2
            """,
            min_lon,
            min_lat,
            max_lon,
            max_lat,
        )

    ways = [
        CouncilWay(
            council=row["council"],
            prow_ref=row["prow_ref"],
            designation=row["designation"],
            geometry=json.loads(row["geometry_json"]),
            attribution=row["attribution"],
        )
        for row in rows
    ]
    return CouncilWaysResponse(ways=ways)


@router.get("/council-ways/authorities", response_model=CouncilAuthoritiesResponse)
async def get_council_authorities(
    pool: asyncpg.Pool = Depends(get_pool),
) -> CouncilAuthoritiesResponse:
    """Return one summary row per authority with council_ways data — the
    region-download feature's picker list, not full way geometry (150+
    authorities' worth of geometry would be far more than a list needs).

    centroid_lon/lat are each authority's own overall bounding-box centre
    (derived from its ways' individual bboxes, not a separately-maintained
    dataset), letting the client sort the list by proximity to the user
    without needing per-authority location data of its own.
    """
    async with pool.acquire() as conn:
        rows = await conn.fetch(
            """
            SELECT
                council,
                count(*) AS way_count,
                max(source_updated_at) AS source_updated_at,
                (min(bbox_min_lon) + max(bbox_max_lon)) / 2 AS centroid_lon,
                (min(bbox_min_lat) + max(bbox_max_lat)) / 2 AS centroid_lat
            FROM council_ways
            GROUP BY council
            ORDER BY council
            """
        )

    authorities = [
        CouncilAuthoritySummary(
            council=row["council"],
            way_count=row["way_count"],
            source_updated_at=row["source_updated_at"],
            centroid_lon=row["centroid_lon"],
            centroid_lat=row["centroid_lat"],
        )
        for row in rows
    ]
    return CouncilAuthoritiesResponse(authorities=authorities)


@router.get(
    "/council-ways/by-authority",
    response_model=CouncilWaysByAuthorityResponse,
)
async def get_council_ways_by_authority(
    council: str,
    pool: asyncpg.Pool = Depends(get_pool),
) -> CouncilWaysByAuthorityResponse:
    """Return every council_ways row for one authority, for the actual
    region-download action (as opposed to /council-ways' bbox-scoped fetch,
    used for ordinary map panning, or /council-ways/authorities' summary-only
    picker list above).
    """
    async with pool.acquire() as conn:
        rows = await conn.fetch(
            """
            SELECT council, prow_ref, designation, geometry_json, attribution,
                   source_updated_at
            FROM council_ways
            WHERE council = $1
            """,
            council,
        )

    if not rows:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail=f"No council_ways data for authority {council!r}",
        )

    ways = [
        CouncilWay(
            council=row["council"],
            prow_ref=row["prow_ref"],
            designation=row["designation"],
            geometry=json.loads(row["geometry_json"]),
            attribution=row["attribution"],
        )
        for row in rows
    ]
    return CouncilWaysByAuthorityResponse(
        council=council,
        source_updated_at=rows[0]["source_updated_at"],
        ways=ways,
    )
