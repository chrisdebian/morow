from fastapi import APIRouter, HTTPException, status
from ..models.schemas import CommunityStatsResponse

router = APIRouter(tags=["stats"])


@router.get("/stats", response_model=CommunityStatsResponse)
async def get_community_stats(period: str | None = None) -> CommunityStatsResponse:
    """Return aggregate community stats for a given month (YYYY-MM).

    Defaults to the current calendar month if period is omitted.
    Returns only aggregate figures — no personal data is exposed.
    """
    raise HTTPException(
        status_code=status.HTTP_501_NOT_IMPLEMENTED,
        detail="Not yet implemented",
    )
