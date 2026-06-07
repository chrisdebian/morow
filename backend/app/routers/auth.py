from fastapi import APIRouter, HTTPException, status
from ..models.schemas import OsmTokenExchangeRequest, TokenResponse

router = APIRouter(tags=["auth"])


@router.post("/auth/exchange", response_model=TokenResponse)
async def exchange_osm_token(body: OsmTokenExchangeRequest) -> TokenResponse:
    """Exchange an OSM OAuth 2.0 access token for a MOROW JWT.

    Verifies the token with the OSM API, creates or updates the user row,
    records consent, and returns a signed JWT for subsequent requests.
    """
    raise HTTPException(
        status_code=status.HTTP_501_NOT_IMPLEMENTED,
        detail="Not yet implemented",
    )
