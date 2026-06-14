"""Tests for GET /api/v1/stats."""

import pytest
from httpx import AsyncClient

from app.database import get_pool
from app.main import app
from app.routers.stats import _parse_period

from .conftest import _FakePool

STATS_URL = "/api/v1/stats"

# ---------------------------------------------------------------------------
# Unit tests for _parse_period helper
# ---------------------------------------------------------------------------


def test_parse_period_valid() -> None:
    start, end_excl, label = _parse_period("2026-06")
    assert label == "2026-06"
    assert start.year == 2026 and start.month == 6 and start.day == 1
    assert end_excl.year == 2026 and end_excl.month == 7 and end_excl.day == 1


def test_parse_period_december_rolls_to_next_year() -> None:
    _, end_excl, label = _parse_period("2026-12")
    assert label == "2026-12"
    assert end_excl.year == 2027 and end_excl.month == 1


def test_parse_period_none_returns_current_month() -> None:
    start, end_excl, label = _parse_period(None)
    # Just verify the label looks like YYYY-MM and the range is one month wide.
    assert len(label) == 7 and label[4] == "-"
    assert (end_excl - start).days >= 28


# ---------------------------------------------------------------------------
# HTTP tests (fake pool)
# ---------------------------------------------------------------------------


def _fake_pool_with_stats(
    total_walks: int = 5,
    total_distance_m: int = 10_000,
    active_users: int = 3,
    new_paths: int = 2,
    activity_rows: list | None = None,
) -> _FakePool:
    """Build a pool stub whose fetch/fetchrow calls return the given stats."""

    totals_row = {
        "total_walks": total_walks,
        "total_distance_m": total_distance_m,
        "active_users": active_users,
    }
    new_paths_row = {"cnt": new_paths}
    activities = activity_rows if activity_rows is not None else []

    call_count = 0

    class _MultiConn:
        def __init__(self) -> None:
            self._call = 0

        async def fetchrow(self, query: str, *args: object) -> object:
            self._call += 1
            if self._call == 1:
                return totals_row
            return new_paths_row

        async def fetch(self, query: str, *args: object) -> list:
            return activities

        def transaction(self):  # noqa: ANN201
            from tests.conftest import _FakeTransaction
            return _FakeTransaction()

    class _MultiPool:
        def acquire(self):  # noqa: ANN201
            return _Ctx()

    class _Ctx:
        async def __aenter__(self) -> _MultiConn:
            return _MultiConn()

        async def __aexit__(self, *args: object) -> None:
            pass

    return _MultiPool()  # type: ignore[return-value]


@pytest.mark.asyncio
async def test_stats_default_period_returns_200(client: AsyncClient) -> None:
    app.dependency_overrides[get_pool] = lambda: _fake_pool_with_stats()
    try:
        resp = await client.get(STATS_URL)
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    data = resp.json()
    assert "period" in data
    assert data["total_walks"] == 5
    assert data["total_km"] == pytest.approx(10.0)
    assert data["active_users"] == 3
    assert data["new_paths_first_walked"] == 2
    assert data["by_activity"] == {}


@pytest.mark.asyncio
async def test_stats_explicit_period(client: AsyncClient) -> None:
    app.dependency_overrides[get_pool] = lambda: _fake_pool_with_stats(
        total_walks=12,
        total_distance_m=25_000,
        active_users=7,
        new_paths=4,
        activity_rows=[
            {"activity": "walking", "distance_m": 20_000, "users": 5},
            {"activity": "cycling", "distance_m": 5_000, "users": 2},
        ],
    )
    try:
        resp = await client.get(STATS_URL, params={"period": "2026-05"})
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    data = resp.json()
    assert data["period"] == "2026-05"
    assert data["total_walks"] == 12
    assert data["total_km"] == pytest.approx(25.0)
    assert data["active_users"] == 7
    assert data["new_paths_first_walked"] == 4
    assert data["by_activity"]["walking"]["km"] == pytest.approx(20.0)
    assert data["by_activity"]["walking"]["users"] == 5
    assert data["by_activity"]["cycling"]["km"] == pytest.approx(5.0)


@pytest.mark.asyncio
async def test_stats_invalid_period_returns_422(client: AsyncClient) -> None:
    resp = await client.get(STATS_URL, params={"period": "not-a-date"})
    assert resp.status_code == 422


@pytest.mark.asyncio
async def test_stats_no_auth_required(client: AsyncClient) -> None:
    """Stats endpoint must be accessible without a JWT."""
    app.dependency_overrides[get_pool] = lambda: _fake_pool_with_stats()
    try:
        resp = await client.get(STATS_URL)
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
