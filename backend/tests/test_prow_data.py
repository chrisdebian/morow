"""Tests for GET /api/v1/prow-ways."""

from unittest.mock import AsyncMock, patch

import pytest
from httpx import AsyncClient

PROW_WAYS_URL = "/api/v1/prow-ways"

_BBOX_PARAMS = {
    "min_lon": -2.2,
    "min_lat": 51.4,
    "max_lon": -2.0,
    "max_lat": 51.5,
}

_OVERPASS_RESPONSE = {
    "elements": [
        {
            "type": "way",
            "id": 1,
            "tags": {"designation": "public_footpath"},
            "geometry": [{"lat": 51.45, "lon": -2.1}, {"lat": 51.46, "lon": -2.11}],
        }
    ]
}


@pytest.mark.asyncio
async def test_proxies_overpass_response_unchanged(client: AsyncClient) -> None:
    with patch(
        "app.routers.prow_data.fetch_prow_ways",
        new=AsyncMock(return_value=_OVERPASS_RESPONSE),
    ) as mock_fetch:
        resp = await client.get(PROW_WAYS_URL, params=_BBOX_PARAMS)

    assert resp.status_code == 200
    assert resp.json() == _OVERPASS_RESPONSE
    mock_fetch.assert_awaited_once_with(-2.2, 51.4, -2.0, 51.5)


@pytest.mark.asyncio
async def test_rejects_inverted_bbox(client: AsyncClient) -> None:
    resp = await client.get(
        PROW_WAYS_URL,
        params={"min_lon": -2.0, "min_lat": 51.4, "max_lon": -2.2, "max_lat": 51.5},
    )
    assert resp.status_code == 422


@pytest.mark.asyncio
async def test_requires_all_bbox_params(client: AsyncClient) -> None:
    resp = await client.get(PROW_WAYS_URL, params={"min_lon": -2.2})
    assert resp.status_code == 422


@pytest.mark.asyncio
async def test_no_auth_required(client: AsyncClient) -> None:
    """PRoW data is public OSM data proxied server-side, not personal — no JWT needed."""
    with patch(
        "app.routers.prow_data.fetch_prow_ways",
        new=AsyncMock(return_value={"elements": []}),
    ):
        resp = await client.get(PROW_WAYS_URL, params=_BBOX_PARAMS)

    assert resp.status_code == 200


@pytest.mark.asyncio
async def test_returns_502_when_overpass_unreachable(client: AsyncClient) -> None:
    from fastapi import HTTPException, status

    with patch(
        "app.routers.prow_data.fetch_prow_ways",
        new=AsyncMock(
            side_effect=HTTPException(
                status_code=status.HTTP_502_BAD_GATEWAY, detail="overpass_unreachable"
            )
        ),
    ):
        resp = await client.get(PROW_WAYS_URL, params=_BBOX_PARAMS)

    assert resp.status_code == 502
