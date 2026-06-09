"""Tests for POST /api/v1/auth/exchange."""

from unittest.mock import AsyncMock, patch

import pytest
from fastapi import HTTPException, status
from httpx import AsyncClient


EXCHANGE_URL = "/api/v1/auth/exchange"

_VALID_OSM_USER = {"id": 123456, "display_name": "TestUser"}

_VALID_BODY = {
    "osm_access_token": "valid_osm_token",
    "consent_accepted": True,
    "privacy_notice_version": 1,
}


@pytest.mark.asyncio
async def test_exchange_returns_jwt_on_valid_token(client: AsyncClient) -> None:
    with patch(
        "app.routers.auth.fetch_osm_user",
        new=AsyncMock(return_value=_VALID_OSM_USER),
    ):
        resp = await client.post(EXCHANGE_URL, json=_VALID_BODY)

    assert resp.status_code == 200
    data = resp.json()
    assert "access_token" in data
    assert data["token_type"] == "bearer"
    assert len(data["access_token"]) > 20  # sanity: looks like a real JWT


@pytest.mark.asyncio
async def test_exchange_rejects_when_consent_not_given(client: AsyncClient) -> None:
    resp = await client.post(
        EXCHANGE_URL,
        json={**_VALID_BODY, "consent_accepted": False},
    )

    assert resp.status_code == 400
    assert resp.json()["detail"] == "consent_required"


@pytest.mark.asyncio
async def test_exchange_rejects_invalid_osm_token(client: AsyncClient) -> None:
    with patch(
        "app.routers.auth.fetch_osm_user",
        new=AsyncMock(
            side_effect=HTTPException(
                status_code=status.HTTP_401_UNAUTHORIZED,
                detail="invalid_osm_token",
            )
        ),
    ):
        resp = await client.post(EXCHANGE_URL, json=_VALID_BODY)

    assert resp.status_code == 401
    assert resp.json()["detail"] == "invalid_osm_token"
