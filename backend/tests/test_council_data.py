"""Tests for GET /api/v1/council-ways."""

import json

import pytest
from httpx import AsyncClient

from app.database import get_pool
from app.main import app

from .conftest import _FakePool

COUNCIL_WAYS_URL = "/api/v1/council-ways"

_WILTSHIRE_ROW = {
    "council": "Wiltshire",
    "prow_ref": "CHIP116",
    "designation": "public_footpath",
    "geometry_json": json.dumps([[[-2.10, 51.46], [-2.11, 51.47]]]),
    "attribution": "Data provided by Wiltshire Council under the Open Government Licence v3.0",
}

_BBOX_PARAMS = {
    "min_lon": -2.2,
    "min_lat": 51.4,
    "max_lon": -2.0,
    "max_lat": 51.5,
}


@pytest.mark.asyncio
async def test_returns_ways_within_bbox(client: AsyncClient) -> None:
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetch_result=[_WILTSHIRE_ROW]
    )
    try:
        resp = await client.get(COUNCIL_WAYS_URL, params=_BBOX_PARAMS)
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    data = resp.json()
    assert len(data["ways"]) == 1
    way = data["ways"][0]
    assert way["council"] == "Wiltshire"
    assert way["prow_ref"] == "CHIP116"
    assert way["designation"] == "public_footpath"
    assert way["geometry"] == [[[-2.10, 51.46], [-2.11, 51.47]]]
    assert "Wiltshire Council" in way["attribution"]


@pytest.mark.asyncio
async def test_returns_empty_list_when_no_ways_in_bbox(
    client: AsyncClient,
) -> None:
    app.dependency_overrides[get_pool] = lambda: _FakePool(fetch_result=[])
    try:
        resp = await client.get(COUNCIL_WAYS_URL, params=_BBOX_PARAMS)
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    assert resp.json()["ways"] == []


@pytest.mark.asyncio
async def test_rejects_inverted_bbox(client: AsyncClient) -> None:
    resp = await client.get(
        COUNCIL_WAYS_URL,
        params={"min_lon": -2.0, "min_lat": 51.4, "max_lon": -2.2, "max_lat": 51.5},
    )
    assert resp.status_code == 422


@pytest.mark.asyncio
async def test_requires_all_bbox_params(client: AsyncClient) -> None:
    resp = await client.get(COUNCIL_WAYS_URL, params={"min_lon": -2.2})
    assert resp.status_code == 422


@pytest.mark.asyncio
async def test_no_auth_required(client: AsyncClient) -> None:
    """Council data is public licensed data, not personal — no JWT needed."""
    app.dependency_overrides[get_pool] = lambda: _FakePool(fetch_result=[])
    try:
        resp = await client.get(COUNCIL_WAYS_URL, params=_BBOX_PARAMS)
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
