from fastapi import APIRouter, HTTPException, status
from ..models.schemas import WayStatusRequest, WayStatusResponse

router = APIRouter(tags=["ways"])


@router.post("/ways/status", response_model=WayStatusResponse)
async def get_way_status(body: WayStatusRequest) -> WayStatusResponse:
    """Query rarity tier and walk counts for a set of OSM way IDs.

    Way IDs not yet in the ways table (never walked on MOROW) are returned
    with walk_count=0, tier='pioneer', walked_by_me=False.
    """
    raise HTTPException(
        status_code=status.HTTP_501_NOT_IMPLEMENTED,
        detail="Not yet implemented",
    )
