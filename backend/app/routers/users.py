import asyncpg
from fastapi import APIRouter, Depends, HTTPException, status

from ..database import get_pool
from ..dependencies import get_current_user_id
from ..models.schemas import UserProfile

router = APIRouter(tags=["users"])


@router.get("/users/me", response_model=UserProfile)
async def get_current_user(
    user_id: int = Depends(get_current_user_id),
    pool: asyncpg.Pool = Depends(get_pool),
) -> UserProfile:
    """Return the authenticated user's profile and total points."""
    async with pool.acquire() as conn:
        row = await conn.fetchrow(
            """
            SELECT u.osm_user_id, u.display_name, u.joined_at, u.default_activity,
                   COALESCE(SUM(p.points), 0) AS total_points
            FROM users u
            LEFT JOIN points_events p ON p.user_id = u.osm_user_id
            WHERE u.osm_user_id = $1
            GROUP BY u.osm_user_id, u.display_name, u.joined_at, u.default_activity
            """,
            user_id,
        )

    if row is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND, detail="User not found"
        )

    return UserProfile(
        osm_user_id=row["osm_user_id"],
        display_name=row["display_name"],
        joined_at=row["joined_at"],
        default_activity=row["default_activity"],
        total_points=row["total_points"],
    )


@router.delete("/users/me", status_code=status.HTTP_204_NO_CONTENT)
async def delete_current_user(
    user_id: int = Depends(get_current_user_id),
    pool: asyncpg.Pool = Depends(get_pool),
) -> None:
    """Delete the authenticated user's account (GDPR Article 17 — right to erasure).

    Personal records (walks, walk_ways, points_events) are hard-deleted via
    ``DELETE FROM walks`` cascading through both foreign keys. The user row
    itself is anonymised rather than removed, so `ways.first_walked_by` stays
    valid and aggregate way statistics (walk_count, first_walked_at) are
    retained — only the display name identifying the user is scrubbed.
    """
    async with pool.acquire() as conn:
        async with conn.transaction():
            await conn.execute("DELETE FROM walks WHERE user_id = $1", user_id)
            await conn.execute(
                """
                UPDATE users
                SET display_name = 'Deleted user', anonymised_at = now()
                WHERE osm_user_id = $1
                """,
                user_id,
            )


@router.get("/users/me/export")
async def export_user_data(
    user_id: int = Depends(get_current_user_id),
    pool: asyncpg.Pool = Depends(get_pool),
) -> dict:
    """Export all personal data for the authenticated user (GDPR Article 15).

    Returns the user's profile, walks, walk_ways, and points_events as a
    downloadable JSON object.
    """
    async with pool.acquire() as conn:
        user_row = await conn.fetchrow(
            """
            SELECT osm_user_id, display_name, joined_at, consent_at,
                   consent_version, default_activity
            FROM users
            WHERE osm_user_id = $1
            """,
            user_id,
        )

        walk_rows = await conn.fetch(
            """
            SELECT walk_id, activity, started_at, ended_at, distance_m, osm_trace_id
            FROM walks
            WHERE user_id = $1
            ORDER BY started_at
            """,
            user_id,
        )

        walk_way_rows = await conn.fetch(
            """
            SELECT ww.walk_id, ww.osm_way_id, ww.distance_m
            FROM walk_ways ww
            JOIN walks w ON w.walk_id = ww.walk_id
            WHERE w.user_id = $1
            """,
            user_id,
        )

        points_rows = await conn.fetch(
            """
            SELECT walk_id, osm_way_id, points, reason, earned_at
            FROM points_events
            WHERE user_id = $1
            ORDER BY earned_at
            """,
            user_id,
        )

    return {
        "user": dict(user_row) if user_row else None,
        "walks": [dict(row) for row in walk_rows],
        "walk_ways": [dict(row) for row in walk_way_rows],
        "points_events": [dict(row) for row in points_rows],
    }
