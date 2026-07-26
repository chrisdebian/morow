import json

import asyncpg
from fastapi import APIRouter, Depends, HTTPException, status

from ..database import get_pool
from ..models.schemas import CouncilWay, CouncilWaysResponse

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
