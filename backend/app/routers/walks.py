from datetime import UTC, datetime
from uuid import UUID

import asyncpg
from fastapi import APIRouter, Depends, HTTPException, Response, status

from ..database import get_pool
from ..dependencies import get_current_user_id
from ..models.schemas import (
    PointsBreakdownItem,
    WalkSubmitRequest,
    WalkSubmitResponse,
)

router = APIRouter(tags=["walks"])


def _tier(prior_count: int) -> tuple[int, str]:
    """Return (multiplier, reason) for a way with the given prior walk count.

    Thresholds per the settled gamification rules:
      0 prior walks  → 3× pioneer  ('first_morow_walk')
      1–4 prior walks → 2× rare    ('rare_path')
      5+ prior walks  → 1× standard ('distance')
    """
    if prior_count == 0:
        return 3, "first_morow_walk"
    if prior_count < 5:
        return 2, "rare_path"
    return 1, "distance"


def _way_points(distance_m: int) -> int:
    """Base points for a single way: 1 pt per 100 m, minimum 1 if distance > 0."""
    if distance_m <= 0:
        return 0
    return max(1, distance_m // 100)


@router.post(
    "/walks", response_model=WalkSubmitResponse, status_code=status.HTTP_201_CREATED
)
async def submit_walk(
    body: WalkSubmitRequest,
    user_id: int = Depends(get_current_user_id),
    pool: asyncpg.Pool = Depends(get_pool),
) -> WalkSubmitResponse:
    """Submit a completed walk and receive a points breakdown.

    Inserts the walk row, upserts each way (incrementing walk_count),
    inserts walk_ways rows, computes and writes points_events.
    The entire operation runs in a single transaction — partial data is never committed.
    """
    breakdown: list[PointsBreakdownItem] = []
    total_points = 0
    ended_at = body.ended_at
    if ended_at.tzinfo is None:  # no offset given: take it as UTC
        ended_at = ended_at.replace(tzinfo=UTC)
    walked_at = min(ended_at, datetime.now(UTC))

    async with pool.acquire() as conn, conn.transaction():
        await conn.execute(
            """
                INSERT INTO walks (walk_id, user_id, activity,
                                   started_at, ended_at, distance_m, osm_trace_id)
                VALUES ($1, $2, $3, $4, $5, $6, $7)
                """,
            body.walk_id,
            user_id,
            body.activity,
            body.started_at,
            body.ended_at,
            body.distance_m,
            body.osm_trace_id,
        )

        for way in body.ways:
            row = await conn.fetchrow(
                "SELECT walk_count FROM ways WHERE osm_way_id = $1",
                way.osm_way_id,
            )
            prior_count: int = row["walk_count"] if row else 0
            multiplier, reason = _tier(prior_count)

            # The walk's own date, not the time it reached us: an imported
            # walk can be years old. Never later than now (a phone with a
            # wrong clock). GREATEST/LEAST skip NULLs, so a path's dates
            # only ever move to a later last walk or an earlier first walk.
            # In SET, ways.* are the values before this update.
            await conn.execute(
                """
                    INSERT INTO ways (osm_way_id, designation, walk_count,
                                     last_walked_at, first_walked_at, first_walked_by)
                    VALUES ($1, $2, 1, $4, $4, $3)
                    ON CONFLICT (osm_way_id) DO UPDATE
                        SET walk_count       = ways.walk_count + 1,
                            last_walked_at   = GREATEST(ways.last_walked_at, $4),
                            first_walked_at  = LEAST(ways.first_walked_at, $4),
                            first_walked_by  = CASE
                                WHEN ways.first_walked_at IS NULL
                                  OR $4 < ways.first_walked_at THEN $3
                                ELSE ways.first_walked_by END
                    """,
                way.osm_way_id,
                way.designation,
                user_id,
                walked_at,
            )

            await conn.execute(
                """
                    INSERT INTO walk_ways (walk_id, osm_way_id, distance_m)
                    VALUES ($1, $2, $3)
                    """,
                body.walk_id,
                way.osm_way_id,
                way.distance_m,
            )

            points = _way_points(way.distance_m) * multiplier
            if points > 0:
                await conn.execute(
                    """
                        INSERT INTO points_events
                            (user_id, walk_id, osm_way_id, points, reason)
                        VALUES ($1, $2, $3, $4, $5)
                        """,
                    user_id,
                    body.walk_id,
                    way.osm_way_id,
                    points,
                    reason,
                )
                breakdown.append(
                    PointsBreakdownItem(
                        osm_way_id=way.osm_way_id, points=points, reason=reason
                    )
                )
                total_points += points

    return WalkSubmitResponse(
        walk_id=body.walk_id,
        total_points=total_points,
        breakdown=breakdown,
    )


@router.delete("/walks/{walk_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_walk(
    walk_id: UUID,
    user_id: int = Depends(get_current_user_id),
    pool: asyncpg.Pool = Depends(get_pool),
) -> Response:
    """Delete one of the current user's walks and undo its effect on the map.

    Removes the walk, its walk_ways and its points_events (both cascade), and
    lowers walk_count on each way it covered. A way left with no walks loses
    its first/last walked details too. Another user's walk gets the same 404
    as a walk that doesn't exist, so this can't be used to probe walk IDs.
    """
    async with pool.acquire() as conn, conn.transaction():
        walk = await conn.fetchrow(
            "SELECT walk_id FROM walks WHERE walk_id = $1 AND user_id = $2 FOR UPDATE",
            walk_id,
            user_id,
        )
        if walk is None:
            raise HTTPException(status_code=status.HTTP_404_NOT_FOUND)

        way_rows = await conn.fetch(
            "SELECT osm_way_id FROM walk_ways WHERE walk_id = $1",
            walk_id,
        )
        await conn.execute("DELETE FROM walks WHERE walk_id = $1", walk_id)
        await conn.execute(
            """
            UPDATE ways
            SET walk_count = GREATEST(walk_count - 1, 0),
                last_walked_at = CASE WHEN walk_count <= 1
                                      THEN NULL ELSE last_walked_at END,
                first_walked_at = CASE WHEN walk_count <= 1
                                       THEN NULL ELSE first_walked_at END,
                first_walked_by = CASE WHEN walk_count <= 1
                                       THEN NULL ELSE first_walked_by END
            WHERE osm_way_id = ANY($1::bigint[])
            """,
            [row["osm_way_id"] for row in way_rows],
        )
    return Response(status_code=status.HTTP_204_NO_CONTENT)
