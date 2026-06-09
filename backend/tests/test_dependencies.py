"""Tests for the get_current_user_id dependency via /api/v1/users/me."""

import pytest
from httpx import AsyncClient

from app.services.jwt_service import create_access_token

ME_URL = "/api/v1/users/me"


@pytest.mark.asyncio
async def test_unauthenticated_request_returns_401(client: AsyncClient) -> None:
    resp = await client.get(ME_URL)

    assert resp.status_code == 403  # HTTPBearer returns 403 when header is absent


@pytest.mark.asyncio
async def test_invalid_token_returns_401(client: AsyncClient) -> None:
    resp = await client.get(ME_URL, headers={"Authorization": "Bearer not.a.real.jwt"})

    assert resp.status_code == 401


@pytest.mark.asyncio
async def test_valid_token_passes_auth_layer(client: AsyncClient) -> None:
    token = create_access_token(osm_user_id=42)
    resp = await client.get(ME_URL, headers={"Authorization": f"Bearer {token}"})

    # Auth succeeded — endpoint is stubbed so 501 is expected, not 401/403
    assert resp.status_code == 501
