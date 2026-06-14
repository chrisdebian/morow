import calendar
from datetime import datetime, timezone

import asyncpg
from fastapi import APIRouter, Depends, HTTPException, status

from ..database import get_pool
from ..models.schemas import ActivityStats, CommunityStatsResponse

router = APIRouter(tags=["stats"])

_VALID_ACTIVITIES = ("walking", "cycling", "horse_riding", "driving")


def _parse_period(period: str | None) -> tuple[datetime, datetime, str]:
    """Return (month_start, month_end_exclusive, label) for the given YYYY-MM string.

    Defaults to the current UTC month when period is None.
    Raises HTTP 422 if the format is invalid.
    """
    if period is None:
        now = datetime.now(timezone.utc)
        year, month = now.year, now.month
    else:
        try:
            parsed = datetime.strptime(period, "%Y-%m")
            year, month = parsed.year, parsed.month
        except ValueError:
            raise HTTPException(
                status_code=status.HTTP_422_UNPROCESSABLE_ENTITY,
                detail="period must be YYYY-MM (e.g. '2026-06')",
            )

    label = f"{year}-{month:02d}"
    last_day = calendar.monthrange(year, month)[1]
    start = datetime(year, month, 1, tzinfo=timezone.utc)
    end = datetime(year, month, last_day, 23, 59, 59, 999999, tzinfo=timezone.utc)
    # Use exclusive upper bound (start of next month) to avoid edge-case drift.
    next_month = month % 12 + 1
    next_year = year + (1 if month == 12 else 0)
    end_excl = datetime(next_year, next_month, 1, tzinfo=timezone.utc)
    return start, end_excl, label


@router.get("/stats", response_model=CommunityStatsResponse)
async def get_community_stats(
    period: str | None = None,
    pool: asyncpg.Pool = Depends(get_pool),
) -> CommunityStatsResponse:
    """Return aggregate community stats for a given month (YYYY-MM).

    Defaults to the current calendar month if period is omitted.
    Returns only aggregate figures — no personal data is exposed.
    No authentication required.
    """
    start, end_excl, label = _parse_period(period)

    async with pool.acquire() as conn:
        totals_row = await conn.fetchrow(
            """
            SELECT
                COUNT(*)                     AS total_walks,
                COALESCE(SUM(distance_m), 0) AS total_distance_m,
                COUNT(DISTINCT user_id)      AS active_users
            FROM walks
            WHERE started_at >= $1 AND started_at < $2
            """,
            start,
            end_excl,
        )

        new_paths_row = await conn.fetchrow(
            """
            SELECT COUNT(*) AS cnt
            FROM ways
            WHERE first_walked_at >= $1 AND first_walked_at < $2
            """,
            start,
            end_excl,
        )

        activity_rows = await conn.fetch(
            """
            SELECT
                activity,
                COALESCE(SUM(distance_m), 0) AS distance_m,
                COUNT(DISTINCT user_id)       AS users
            FROM walks
            WHERE started_at >= $1 AND started_at < $2
            GROUP BY activity
            """,
            start,
            end_excl,
        )

    by_activity: dict[str, ActivityStats] = {}
    for row in activity_rows:
        by_activity[row["activity"]] = ActivityStats(
            km=round(row["distance_m"] / 1000.0, 3),
            users=row["users"],
        )

    return CommunityStatsResponse(
        period=label,
        total_walks=totals_row["total_walks"],
        total_km=round(totals_row["total_distance_m"] / 1000.0, 3),
        new_paths_first_walked=new_paths_row["cnt"],
        active_users=totals_row["active_users"],
        by_activity=by_activity,
    )
