"""Tests for GET /api/v1/council-ways."""

import json
from datetime import UTC, datetime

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


AUTHORITIES_URL = "/api/v1/council-ways/authorities"

_WILTSHIRE_AUTHORITY_ROW = {
    "council": "Wiltshire",
    "way_count": 14103,
    "source_updated_at": datetime(2025, 7, 14, tzinfo=UTC),
    "centroid_lon": -1.95,
    "centroid_lat": 51.35,
}


@pytest.mark.asyncio
async def test_authorities_returns_one_summary_row_per_authority(
    client: AsyncClient,
) -> None:
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetch_result=[_WILTSHIRE_AUTHORITY_ROW]
    )
    try:
        resp = await client.get(AUTHORITIES_URL)
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    data = resp.json()
    assert len(data["authorities"]) == 1
    authority = data["authorities"][0]
    assert authority["council"] == "Wiltshire"
    assert authority["way_count"] == 14103
    assert authority["source_updated_at"] == "2025-07-14T00:00:00Z"
    assert authority["centroid_lon"] == -1.95
    assert authority["centroid_lat"] == 51.35


@pytest.mark.asyncio
async def test_authorities_allows_null_source_updated_at(client: AsyncClient) -> None:
    # A direct-ingestion authority (e.g. Enfield) that predates the
    # source_updated_at backfill - the endpoint must not choke on it.
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetch_result=[{**_WILTSHIRE_AUTHORITY_ROW, "source_updated_at": None}]
    )
    try:
        resp = await client.get(AUTHORITIES_URL)
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    assert resp.json()["authorities"][0]["source_updated_at"] is None


@pytest.mark.asyncio
async def test_authorities_no_auth_required(client: AsyncClient) -> None:
    app.dependency_overrides[get_pool] = lambda: _FakePool(fetch_result=[])
    try:
        resp = await client.get(AUTHORITIES_URL)
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200


BY_AUTHORITY_URL = "/api/v1/council-ways/by-authority"


@pytest.mark.asyncio
async def test_by_authority_returns_every_way_for_that_council(
    client: AsyncClient,
) -> None:
    row = {**_WILTSHIRE_ROW, "source_updated_at": datetime(2025, 7, 14, tzinfo=UTC)}
    app.dependency_overrides[get_pool] = lambda: _FakePool(fetch_result=[row])
    try:
        resp = await client.get(BY_AUTHORITY_URL, params={"council": "Wiltshire"})
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    data = resp.json()
    assert data["council"] == "Wiltshire"
    assert data["source_updated_at"] == "2025-07-14T00:00:00Z"
    assert len(data["ways"]) == 1
    assert data["ways"][0]["prow_ref"] == "CHIP116"


@pytest.mark.asyncio
async def test_by_authority_404s_for_unknown_council(client: AsyncClient) -> None:
    app.dependency_overrides[get_pool] = lambda: _FakePool(fetch_result=[])
    try:
        resp = await client.get(
            BY_AUTHORITY_URL, params={"council": "Not A Real Council"}
        )
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 404


@pytest.mark.asyncio
async def test_by_authority_no_auth_required(client: AsyncClient) -> None:
    row = {**_WILTSHIRE_ROW, "source_updated_at": None}
    app.dependency_overrides[get_pool] = lambda: _FakePool(fetch_result=[row])
    try:
        resp = await client.get(BY_AUTHORITY_URL, params={"council": "Wiltshire"})
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
