"""Auth router — OSM token exchange for a MOROW JWT."""

from asyncpg import Pool
from fastapi import APIRouter, Depends, HTTPException, status

from ..database import get_pool
from ..models.schemas import OsmTokenExchangeRequest, TokenResponse
from ..services.auth_service import fetch_osm_user
from ..services.jwt_service import create_access_token

router = APIRouter(tags=["auth"])


@router.post("/auth/exchange", response_model=TokenResponse)
async def exchange_osm_token(
    body: OsmTokenExchangeRequest,
    pool: Pool = Depends(get_pool),
) -> TokenResponse:
    """Exchange an OSM OAuth 2.0 access token for a MOROW JWT.

    Verifies the token with the OSM API, creates or updates the user row,
    records consent, and returns a signed JWT for subsequent requests.
    """
    if not body.consent_accepted:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="consent_required",
        )

    osm_user = await fetch_osm_user(body.osm_access_token)
    osm_user_id: int = osm_user["id"]
    display_name: str = osm_user["display_name"]

    async with pool.acquire() as conn:
        await conn.execute(
            """
            INSERT INTO users (osm_user_id, display_name, consent_at, consent_version)
            VALUES ($1, $2, now(), $3)
            ON CONFLICT (osm_user_id) DO UPDATE SET
                display_name = EXCLUDED.display_name,
                consent_at   = now(),
                consent_version = EXCLUDED.consent_version
            """,
            osm_user_id,
            display_name,
            body.privacy_notice_version,
        )

    return TokenResponse(access_token=create_access_token(osm_user_id))
