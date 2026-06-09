from fastapi import APIRouter, Depends, HTTPException, status

from ..dependencies import get_current_user_id
from ..models.schemas import UserProfile

router = APIRouter(tags=["users"])


@router.get("/users/me", response_model=UserProfile)
async def get_current_user(
    user_id: int = Depends(get_current_user_id),
) -> UserProfile:
    """Return the authenticated user's profile and total points."""
    raise HTTPException(
        status_code=status.HTTP_501_NOT_IMPLEMENTED,
        detail="Not yet implemented",
    )


@router.delete("/users/me", status_code=status.HTTP_204_NO_CONTENT)
async def delete_current_user(
    user_id: int = Depends(get_current_user_id),
) -> None:
    """Delete the authenticated user's account (GDPR Article 17 — right to erasure).

    Cascades through walks, walk_ways, and points_events via ON DELETE CASCADE.
    The user row is anonymised rather than hard-deleted, retaining aggregate way
    statistics while removing personal data.
    """
    raise HTTPException(
        status_code=status.HTTP_501_NOT_IMPLEMENTED,
        detail="Not yet implemented",
    )


@router.get("/users/me/export")
async def export_user_data(
    user_id: int = Depends(get_current_user_id),
) -> dict:
    """Export all personal data for the authenticated user (GDPR Article 15).

    Returns walks, walk_ways, and points_events as a downloadable JSON object.
    """
    raise HTTPException(
        status_code=status.HTTP_501_NOT_IMPLEMENTED,
        detail="Not yet implemented",
    )
