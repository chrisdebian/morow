"""Tests for POST /api/v1/walks."""

from datetime import UTC, datetime

import pytest
from httpx import AsyncClient

from app.database import get_pool
from app.main import app
from app.routers.walks import _tier, _way_points
from app.services.jwt_service import create_access_token

from .conftest import _FakeConn, _FakePool

WALKS_URL = "/api/v1/walks"

_STARTED = "2026-06-10T09:00:00Z"
_ENDED = "2026-06-10T10:00:00Z"


def _auth(user_id: int = 42) -> dict:
    return {"Authorization": f"Bearer {create_access_token(osm_user_id=user_id)}"}


def _body(**overrides: object) -> dict:
    base: dict = {
        "walk_id": "11111111-1111-1111-1111-111111111111",
        "activity": "walking",
        "started_at": _STARTED,
        "ended_at": _ENDED,
        "distance_m": 500,
        "ways": [],
    }
    base.update(overrides)
    return base


def _way(osm_way_id: int = 1001, distance_m: int = 500) -> dict:
    return {
        "osm_way_id": osm_way_id,
        "distance_m": distance_m,
        "designation": "public_footpath",
    }


# ---------------------------------------------------------------------------
# Unit tests for pure helpers
# ---------------------------------------------------------------------------


def test_tier_pioneer() -> None:
    assert _tier(0) == (3, "first_morow_walk")


def test_tier_rare_lower_bound() -> None:
    assert _tier(1) == (2, "rare_path")


def test_tier_rare_upper_bound() -> None:
    assert _tier(4) == (2, "rare_path")


def test_tier_established() -> None:
    assert _tier(5) == (1, "distance")
    assert _tier(100) == (1, "distance")


def test_way_points_zero_distance() -> None:
    assert _way_points(0) == 0


def test_way_points_short_path() -> None:
    assert _way_points(50) == 1  # minimum 1 when distance > 0


def test_way_points_standard() -> None:
    assert _way_points(300) == 3
    assert _way_points(1000) == 10


# ---------------------------------------------------------------------------
# Auth guard tests (no DB interaction needed — pool is the default fake)
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_submit_walk_no_token_returns_401(client: AsyncClient) -> None:
    resp = await client.post(WALKS_URL, json=_body())

    assert resp.status_code == 401


@pytest.mark.asyncio
async def test_submit_walk_invalid_token_returns_401(client: AsyncClient) -> None:
    resp = await client.post(
        WALKS_URL,
        headers={"Authorization": "Bearer not.a.real.jwt"},
        json=_body(),
    )

    assert resp.status_code == 401


# ---------------------------------------------------------------------------
# Happy-path tests
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_submit_walk_no_ways_returns_zero_points(client: AsyncClient) -> None:
    resp = await client.post(WALKS_URL, headers=_auth(), json=_body(ways=[]))

    assert resp.status_code == 201
    data = resp.json()
    assert data["walk_id"] == "11111111-1111-1111-1111-111111111111"
    assert data["total_points"] == 0
    assert data["breakdown"] == []


@pytest.mark.asyncio
async def test_submit_walk_pioneer_way_scores_3x(client: AsyncClient) -> None:
    """Way not yet in DB (fetchrow → None) → pioneer tier → 3× multiplier."""
    # 500 m → base 5 pts × 3 = 15 pts
    resp = await client.post(
        WALKS_URL,
        headers=_auth(),
        json=_body(ways=[_way(distance_m=500)]),
    )

    assert resp.status_code == 201
    data = resp.json()
    assert data["total_points"] == 15
    assert len(data["breakdown"]) == 1
    assert data["breakdown"][0]["reason"] == "first_morow_walk"
    assert data["breakdown"][0]["points"] == 15
    assert data["breakdown"][0]["osm_way_id"] == 1001


@pytest.mark.asyncio
async def test_submit_walk_rare_way_scores_2x(client: AsyncClient) -> None:
    """Way with prior walk_count=3 → rare tier → 2× multiplier."""
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetchrow_result={"walk_count": 3}
    )
    try:
        resp = await client.post(
            WALKS_URL,
            headers=_auth(),
            json=_body(ways=[_way(distance_m=300)]),
        )
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 201
    data = resp.json()
    assert data["total_points"] == 6  # base 3 × 2
    assert data["breakdown"][0]["reason"] == "rare_path"


@pytest.mark.asyncio
async def test_submit_walk_established_way_scores_1x(client: AsyncClient) -> None:
    """Way with prior walk_count=10 → established tier → 1× multiplier."""
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetchrow_result={"walk_count": 10}
    )
    try:
        resp = await client.post(
            WALKS_URL,
            headers=_auth(),
            json=_body(ways=[_way(distance_m=200)]),
        )
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 201
    data = resp.json()
    assert data["total_points"] == 2  # base 2 × 1
    assert data["breakdown"][0]["reason"] == "distance"


@pytest.mark.asyncio
async def test_submit_walk_multiple_ways_sums_correctly(client: AsyncClient) -> None:
    """Two pioneer ways; points summed in breakdown and total."""
    ways = [
        _way(osm_way_id=1001, distance_m=200),
        _way(osm_way_id=1002, distance_m=300),
    ]
    resp = await client.post(
        WALKS_URL, headers=_auth(), json=_body(distance_m=500, ways=ways)
    )

    assert resp.status_code == 201
    data = resp.json()
    # way 1: base 2 × 3 = 6; way 2: base 3 × 3 = 9; total = 15
    assert data["total_points"] == 15
    assert len(data["breakdown"]) == 2


@pytest.mark.asyncio
async def test_submit_walk_zero_distance_way_excluded_from_breakdown(
    client: AsyncClient,
) -> None:
    """A way with distance_m=0 earns 0 points and is omitted from the breakdown."""
    resp = await client.post(
        WALKS_URL,
        headers=_auth(),
        json=_body(distance_m=0, ways=[_way(distance_m=0)]),
    )

    assert resp.status_code == 201
    data = resp.json()
    assert data["total_points"] == 0
    assert data["breakdown"] == []


# ---------------------------------------------------------------------------
# DELETE /api/v1/walks/{walk_id}
# ---------------------------------------------------------------------------

_WALK_ID = "11111111-1111-1111-1111-111111111111"


@pytest.mark.asyncio
async def test_delete_walk_no_token_returns_401(client: AsyncClient) -> None:
    resp = await client.delete(f"{WALKS_URL}/{_WALK_ID}")
    assert resp.status_code == 401


@pytest.mark.asyncio
async def test_delete_walk_not_found_or_not_owner_returns_404(
    client: AsyncClient,
) -> None:
    app.dependency_overrides[get_pool] = lambda: _FakePool(fetchrow_result=None)
    resp = await client.delete(f"{WALKS_URL}/{_WALK_ID}", headers=_auth())
    assert resp.status_code == 404


@pytest.mark.asyncio
async def test_delete_walk_success_returns_204(client: AsyncClient) -> None:
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetchrow_result={"walk_id": _WALK_ID},
        fetch_result=[{"osm_way_id": 1001}],
    )
    resp = await client.delete(f"{WALKS_URL}/{_WALK_ID}", headers=_auth())
    assert resp.status_code == 204
    assert resp.content == b""


@pytest.mark.asyncio
async def test_delete_walk_bad_id_returns_422(client: AsyncClient) -> None:
    resp = await client.delete(f"{WALKS_URL}/not-a-uuid", headers=_auth())
    assert resp.status_code == 422


# ---------------------------------------------------------------------------
# Path dates come from the walk, not the time it arrives (imported walks)
# ---------------------------------------------------------------------------


class _RecordingPool(_FakePool):
    """A _FakePool that keeps its connection, so tests can read the SQL."""

    def __init__(self) -> None:
        super().__init__()
        self.conn = _FakeConn()

    def acquire(self) -> "_RecordingPool":
        return self

    async def __aenter__(self) -> _FakeConn:
        return self.conn

    async def __aexit__(self, *args: object) -> None:
        pass


async def _submit_and_get_ways_upsert(
    client: AsyncClient, **body: object
) -> tuple[str, tuple]:
    pool = _RecordingPool()
    app.dependency_overrides[get_pool] = lambda: pool
    try:
        resp = await client.post(
            WALKS_URL, headers=_auth(), json=_body(ways=[_way()], **body)
        )
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()
    assert resp.status_code == 201
    return next((q, args) for q, args in pool.conn.executed if "INSERT INTO ways" in q)


@pytest.mark.asyncio
async def test_submit_walk_dates_paths_by_the_walk_not_now(
    client: AsyncClient,
) -> None:
    query, args = await _submit_and_get_ways_upsert(
        client, started_at="2019-05-04T09:00:00Z", ended_at="2019-05-04T12:00:00Z"
    )

    assert args[3] == datetime(2019, 5, 4, 12, tzinfo=UTC)
    assert "now()" not in query


@pytest.mark.asyncio
async def test_submit_walk_never_moves_path_dates_the_wrong_way(
    client: AsyncClient,
) -> None:
    query, _ = await _submit_and_get_ways_upsert(client)

    assert "GREATEST(ways.last_walked_at, $4)" in query
    assert "LEAST(ways.first_walked_at, $4)" in query
    assert "$4 < ways.first_walked_at THEN $3" in query


@pytest.mark.asyncio
async def test_submit_walk_future_date_is_capped_at_now(client: AsyncClient) -> None:
    before = datetime.now(UTC)
    _, args = await _submit_and_get_ways_upsert(
        client, started_at="2099-01-01T09:00:00Z", ended_at="2099-01-01T10:00:00Z"
    )

    assert before <= args[3] <= datetime.now(UTC)


@pytest.mark.asyncio
async def test_submit_walk_date_without_offset_is_taken_as_utc(
    client: AsyncClient,
) -> None:
    _, args = await _submit_and_get_ways_upsert(
        client, started_at="2020-03-01T09:00:00", ended_at="2020-03-01T10:00:00"
    )

    assert args[3] == datetime(2020, 3, 1, 10, tzinfo=UTC)
