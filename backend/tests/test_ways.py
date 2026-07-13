"""Tests for POST /api/v1/ways/status and GET /api/v1/ways/history."""

import pytest
from httpx import AsyncClient

from app.database import get_pool
from app.main import app
from app.routers.ways import _tier_name
from app.services.jwt_service import create_access_token

from .conftest import _FakePool

WAYS_STATUS_URL = "/api/v1/ways/status"
WAYS_HISTORY_URL = "/api/v1/ways/history"

WAYS_URL = WAYS_STATUS_URL  # kept for backwards-compat with existing tests


def _auth(user_id: int = 42) -> dict:
    return {"Authorization": f"Bearer {create_access_token(osm_user_id=user_id)}"}


def _row(osm_way_id: int, walk_count: int, walked_by_me: bool = False) -> dict:
    """Build a fake asyncpg-compatible row (plain dict)."""
    return {
        "osm_way_id": osm_way_id,
        "walk_count": walk_count,
        "walked_by_me": walked_by_me,
    }


# ---------------------------------------------------------------------------
# Unit tests for pure helper
# ---------------------------------------------------------------------------


def test_tier_name_pioneer() -> None:
    assert _tier_name(0) == "pioneer"


def test_tier_name_rare_boundaries() -> None:
    assert _tier_name(1) == "rare"
    assert _tier_name(4) == "rare"


def test_tier_name_established() -> None:
    assert _tier_name(5) == "established"
    assert _tier_name(999) == "established"


# ---------------------------------------------------------------------------
# Auth guard tests
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_way_status_no_token_returns_401(client: AsyncClient) -> None:
    resp = await client.post(WAYS_URL, json={"osm_way_ids": [1001]})

    assert resp.status_code == 401


@pytest.mark.asyncio
async def test_way_status_invalid_token_returns_401(client: AsyncClient) -> None:
    resp = await client.post(
        WAYS_URL,
        headers={"Authorization": "Bearer not.a.real.jwt"},
        json={"osm_way_ids": [1001]},
    )

    assert resp.status_code == 401


# ---------------------------------------------------------------------------
# Happy-path tests
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_way_status_empty_list_returns_empty(client: AsyncClient) -> None:
    resp = await client.post(WAYS_URL, headers=_auth(), json={"osm_way_ids": []})

    assert resp.status_code == 200
    assert resp.json() == {"ways": []}


@pytest.mark.asyncio
async def test_way_status_unknown_ways_return_pioneer_defaults(
    client: AsyncClient,
) -> None:
    """Way IDs not in the DB get walk_count=0, tier='pioneer', walked_by_me=False."""
    # fetch_result is empty → both ways are unknown
    resp = await client.post(
        WAYS_URL,
        headers=_auth(),
        json={"osm_way_ids": [1001, 1002]},
    )

    assert resp.status_code == 200
    ways = resp.json()["ways"]
    assert len(ways) == 2
    for w in ways:
        assert w["walk_count"] == 0
        assert w["tier"] == "pioneer"
        assert w["walked_by_me"] is False


@pytest.mark.asyncio
async def test_way_status_known_ways_return_correct_tier(
    client: AsyncClient,
) -> None:
    """Ways in the DB are returned with correct walk_count and tier."""
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetch_result=[
            _row(1001, walk_count=0),
            _row(1002, walk_count=3),
            _row(1003, walk_count=10),
        ]
    )
    try:
        resp = await client.post(
            WAYS_URL,
            headers=_auth(),
            json={"osm_way_ids": [1001, 1002, 1003]},
        )
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    ways = {w["osm_way_id"]: w for w in resp.json()["ways"]}
    assert ways[1001]["tier"] == "pioneer"
    assert ways[1002]["tier"] == "rare"
    assert ways[1003]["tier"] == "established"
    assert ways[1002]["walk_count"] == 3
    assert ways[1003]["walk_count"] == 10


@pytest.mark.asyncio
async def test_way_status_walked_by_me_flag(client: AsyncClient) -> None:
    """walked_by_me reflects whether the authenticated user has walked the way."""
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetch_result=[
            _row(1001, walk_count=5, walked_by_me=True),
            _row(1002, walk_count=5, walked_by_me=False),
        ]
    )
    try:
        resp = await client.post(
            WAYS_URL,
            headers=_auth(),
            json={"osm_way_ids": [1001, 1002]},
        )
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    ways = {w["osm_way_id"]: w for w in resp.json()["ways"]}
    assert ways[1001]["walked_by_me"] is True
    assert ways[1002]["walked_by_me"] is False


@pytest.mark.asyncio
async def test_way_status_mixed_known_and_unknown(client: AsyncClient) -> None:
    """Known ways return DB data; unknown ways return pioneer defaults."""
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetch_result=[_row(1001, walk_count=2)]
    )
    try:
        resp = await client.post(
            WAYS_URL,
            headers=_auth(),
            json={"osm_way_ids": [1001, 9999]},
        )
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    ways = {w["osm_way_id"]: w for w in resp.json()["ways"]}
    assert ways[1001]["tier"] == "rare"
    assert ways[1001]["walk_count"] == 2
    assert ways[9999]["tier"] == "pioneer"
    assert ways[9999]["walk_count"] == 0
    assert ways[9999]["walked_by_me"] is False


@pytest.mark.asyncio
async def test_way_status_preserves_input_order(client: AsyncClient) -> None:
    """Response ways appear in the same order as the input list."""
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetch_result=[
            _row(3, walk_count=1),
            _row(1, walk_count=7),
            _row(2, walk_count=0),
        ]
    )
    try:
        resp = await client.post(
            WAYS_URL,
            headers=_auth(),
            json={"osm_way_ids": [1, 2, 3]},
        )
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    ids = [w["osm_way_id"] for w in resp.json()["ways"]]
    assert ids == [1, 2, 3]


# ---------------------------------------------------------------------------
# GET /api/v1/ways/history
# ---------------------------------------------------------------------------


def _history_row(
    osm_way_id: int,
    walk_count: int = 1,
    last_walked_at: str | None = "2026-06-12T10:00:00+00:00",
) -> dict:
    """Build a fake asyncpg-compatible row for the history query."""
    return {
        "osm_way_id": osm_way_id,
        "walk_count": walk_count,
        "last_walked_at": last_walked_at,
    }


@pytest.mark.asyncio
async def test_ways_history_no_token_returns_401(client: AsyncClient) -> None:
    resp = await client.get(WAYS_HISTORY_URL)

    assert resp.status_code == 401


@pytest.mark.asyncio
async def test_ways_history_invalid_token_returns_401(client: AsyncClient) -> None:
    resp = await client.get(
        WAYS_HISTORY_URL,
        headers={"Authorization": "Bearer not.a.real.jwt"},
    )

    assert resp.status_code == 401


@pytest.mark.asyncio
async def test_ways_history_no_walks_returns_empty(client: AsyncClient) -> None:
    resp = await client.get(WAYS_HISTORY_URL, headers=_auth())

    assert resp.status_code == 200
    assert resp.json() == {"ways": []}


@pytest.mark.asyncio
async def test_ways_history_returns_walked_ways(client: AsyncClient) -> None:
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetch_result=[
            _history_row(1001, walk_count=1),
            _history_row(1002, walk_count=3),
        ]
    )
    try:
        resp = await client.get(WAYS_HISTORY_URL, headers=_auth())
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    ways = resp.json()["ways"]
    assert len(ways) == 2
    assert ways[0]["osm_way_id"] == 1001
    assert ways[1]["osm_way_id"] == 1002


@pytest.mark.asyncio
async def test_ways_history_tier_computed_from_walk_count(
    client: AsyncClient,
) -> None:
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetch_result=[
            _history_row(1001, walk_count=0),
            _history_row(1002, walk_count=4),
            _history_row(1003, walk_count=5),
        ]
    )
    try:
        resp = await client.get(WAYS_HISTORY_URL, headers=_auth())
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    ways = {w["osm_way_id"]: w for w in resp.json()["ways"]}
    assert ways[1001]["tier"] == "pioneer"
    assert ways[1002]["tier"] == "rare"
    assert ways[1003]["tier"] == "established"


@pytest.mark.asyncio
async def test_ways_history_includes_last_walked_at(client: AsyncClient) -> None:
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetch_result=[_history_row(1001, last_walked_at="2026-06-10T08:00:00+00:00")]
    )
    try:
        resp = await client.get(WAYS_HISTORY_URL, headers=_auth())
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    ways = resp.json()["ways"]
    assert ways[0]["last_walked_at"] == "2026-06-10T08:00:00Z"


@pytest.mark.asyncio
async def test_ways_history_null_last_walked_at_allowed(client: AsyncClient) -> None:
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetch_result=[_history_row(1001, last_walked_at=None)]
    )
    try:
        resp = await client.get(WAYS_HISTORY_URL, headers=_auth())
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    assert resp.json()["ways"][0]["last_walked_at"] is None
