from fastapi import APIRouter, HTTPException, status
from ..models.schemas import WalkSubmitRequest, WalkSubmitResponse

router = APIRouter(tags=["walks"])


@router.post(
    "/walks", response_model=WalkSubmitResponse, status_code=status.HTTP_201_CREATED
)
async def submit_walk(body: WalkSubmitRequest) -> WalkSubmitResponse:
    """Submit a completed walk and receive a points breakdown.

    Inserts the walk row, upserts each way (incrementing walk_count),
    inserts walk_ways rows, computes and writes points_events.
    The entire operation runs in a single transaction — partial data is never committed.
    """
    raise HTTPException(
        status_code=status.HTTP_501_NOT_IMPLEMENTED,
        detail="Not yet implemented",
    )
