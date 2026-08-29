import asyncpg
from fastapi import APIRouter, Depends

from ..database import get_pool
from ..dependencies import get_current_user_id
from ..models.schemas import (
    WayHistoryItem,
    WaysHistoryResponse,
    WayStatus,
    WayStatusRequest,
    WayStatusResponse,
)

router = APIRouter(tags=["ways"])


def _tier_name(walk_count: int) -> str:
    """Map a total walk count to the display tier name.

    Thresholds per the settled gamification rules:
      0 walks  → 'pioneer'
      1–4      → 'rare'
      5+       → 'established'
    """
    if walk_count == 0:
        return "pioneer"
    if walk_count < 5:
        return "rare"
    return "established"


@router.post("/ways/status", response_model=WayStatusResponse)
async def get_way_status(
    body: WayStatusRequest,
    user_id: int = Depends(get_current_user_id),
    pool: asyncpg.Pool = Depends(get_pool),
) -> WayStatusResponse:
    """Query rarity tier and walk counts for a set of OSM way IDs.

    Way IDs not yet in the ways table (never walked on MOROW) are returned
    with walk_count=0, tier='pioneer', walked_by_me=False.
    Response preserves the order of the input list.
    """
    if not body.osm_way_ids:
        return WayStatusResponse(ways=[])

    async with pool.acquire() as conn:
        rows = await conn.fetch(
            """
            SELECT
                w.osm_way_id,
                w.walk_count,
                (me.osm_way_id IS NOT NULL) AS walked_by_me
            FROM ways w
            LEFT JOIN (
                SELECT DISTINCT ww.osm_way_id
                FROM walk_ways ww
                JOIN walks wk ON wk.walk_id = ww.walk_id
                WHERE wk.user_id = $2
                  AND ww.osm_way_id = ANY($1)
            ) me ON me.osm_way_id = w.osm_way_id
            WHERE w.osm_way_id = ANY($1)
            """,
            body.osm_way_ids,
            user_id,
        )

    known = {row["osm_way_id"]: row for row in rows}
    ways = []
    for way_id in body.osm_way_ids:
        if way_id in known:
            row = known[way_id]
            walk_count: int = row["walk_count"]
            ways.append(
                WayStatus(
                    osm_way_id=way_id,
                    walk_count=walk_count,
                    tier=_tier_name(walk_count),
                    walked_by_me=row["walked_by_me"],
                )
            )
        else:
            ways.append(
                WayStatus(
                    osm_way_id=way_id,
                    walk_count=0,
                    tier="pioneer",
                    walked_by_me=False,
                )
            )

    return WayStatusResponse(ways=ways)


@router.get("/ways/history", response_model=WaysHistoryResponse)
async def get_ways_history(
    user_id: int = Depends(get_current_user_id),
    pool: asyncpg.Pool = Depends(get_pool),
) -> WaysHistoryResponse:
    """Return all OSM way IDs ever walked by the current user.

    Results are ordered by osm_way_id. Bbox spatial filtering will be added
    in a future migration once way geometry is persisted in the database.
    walk_count and tier reflect the global (all-user) totals, matching the
    values shown by POST /ways/status.
    """
    async with pool.acquire() as conn:
        rows = await conn.fetch(
            """
            SELECT w.osm_way_id, w.walk_count, w.last_walked_at
            FROM ways w
            WHERE EXISTS (
                SELECT 1
                FROM walk_ways ww
                JOIN walks wk ON wk.walk_id = ww.walk_id
                WHERE ww.osm_way_id = w.osm_way_id
                  AND wk.user_id = $1
            )
            ORDER BY w.osm_way_id
            """,
            user_id,
        )

    return WaysHistoryResponse(
        ways=[
            WayHistoryItem(
                osm_way_id=row["osm_way_id"],
                walk_count=row["walk_count"],
                tier=_tier_name(row["walk_count"]),
                last_walked_at=row["last_walked_at"],
            )
            for row in rows
        ]
    )
