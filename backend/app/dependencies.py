"""Reusable FastAPI dependencies shared across routers."""

from fastapi import Depends
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from .services.jwt_service import decode_access_token

_bearer = HTTPBearer()


async def get_current_user_id(
    credentials: HTTPAuthorizationCredentials = Depends(_bearer),
) -> int:
    """Verify the MOROW JWT from the Authorization header and return the OSM user ID.

    Raises 401 if the header is missing, malformed, or the token is invalid/expired.
    HTTPBearer handles missing/malformed headers automatically.
    """
    return decode_access_token(credentials.credentials)
