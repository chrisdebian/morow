"""OSM API helpers used by the auth router."""

import httpx
from fastapi import HTTPException, status

_OSM_USER_URL = "https://api.openstreetmap.org/api/0.6/user/details.json"


async def fetch_osm_user(osm_access_token: str) -> dict:
    """Verify an OSM OAuth 2.0 token and return the user's details dict.

    Raises HTTPException 401 if the token is rejected by OSM.
    Raises HTTPException 502 if the OSM API is unreachable.
    """
    try:
        async with httpx.AsyncClient(timeout=10.0) as client:
            resp = await client.get(
                _OSM_USER_URL,
                headers={"Authorization": f"Bearer {osm_access_token}"},
            )
    except httpx.RequestError as exc:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="osm_api_unreachable",
        ) from exc

    if resp.status_code == 401:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="invalid_osm_token",
        )
    if not resp.is_success:
        raise HTTPException(
            status_code=status.HTTP_502_BAD_GATEWAY,
            detail="osm_api_error",
        )

    return resp.json()["user"]
