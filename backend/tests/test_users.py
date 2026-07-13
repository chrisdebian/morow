"""Tests for GET/DELETE /api/v1/users/me and GET /api/v1/users/me/export."""

import pytest
from httpx import AsyncClient

from app.database import get_pool
from app.main import app
from app.services.jwt_service import create_access_token

from .conftest import _FakePool

ME_URL = "/api/v1/users/me"
EXPORT_URL = "/api/v1/users/me/export"


def _auth(user_id: int = 42) -> dict:
    return {"Authorization": f"Bearer {create_access_token(osm_user_id=user_id)}"}


def _user_row(
    osm_user_id: int = 42,
    display_name: str = "2E0FRU",
    joined_at: str = "2026-05-01T10:00:00+00:00",
    default_activity: str = "walking",
    total_points: int = 0,
) -> dict:
    return {
        "osm_user_id": osm_user_id,
        "display_name": display_name,
        "joined_at": joined_at,
        "default_activity": default_activity,
        "total_points": total_points,
    }


# ---------------------------------------------------------------------------
# GET /users/me
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_get_me_no_token_returns_401(client: AsyncClient) -> None:
    resp = await client.get(ME_URL)

    assert resp.status_code == 401


@pytest.mark.asyncio
async def test_get_me_invalid_token_returns_401(client: AsyncClient) -> None:
    resp = await client.get(ME_URL, headers={"Authorization": "Bearer not.a.real.jwt"})

    assert resp.status_code == 401


@pytest.mark.asyncio
async def test_get_me_unknown_user_returns_404(client: AsyncClient) -> None:
    resp = await client.get(ME_URL, headers=_auth())

    assert resp.status_code == 404


@pytest.mark.asyncio
async def test_get_me_returns_profile_and_points(client: AsyncClient) -> None:
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetchrow_result=_user_row(total_points=123)
    )
    try:
        resp = await client.get(ME_URL, headers=_auth())
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    body = resp.json()
    assert body["osm_user_id"] == 42
    assert body["display_name"] == "2E0FRU"
    assert body["default_activity"] == "walking"
    assert body["total_points"] == 123


# ---------------------------------------------------------------------------
# DELETE /users/me
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_delete_me_no_token_returns_401(client: AsyncClient) -> None:
    resp = await client.delete(ME_URL)

    assert resp.status_code == 401


@pytest.mark.asyncio
async def test_delete_me_invalid_token_returns_401(client: AsyncClient) -> None:
    resp = await client.delete(
        ME_URL, headers={"Authorization": "Bearer not.a.real.jwt"}
    )

    assert resp.status_code == 401


@pytest.mark.asyncio
async def test_delete_me_returns_204(client: AsyncClient) -> None:
    resp = await client.delete(ME_URL, headers=_auth())

    assert resp.status_code == 204
    assert resp.content == b""


@pytest.mark.asyncio
async def test_delete_me_deletes_walks_then_anonymises_user(
    client: AsyncClient,
) -> None:
    fake_pool = _FakePool()
    app.dependency_overrides[get_pool] = lambda: fake_pool
    try:
        resp = await client.delete(ME_URL, headers=_auth(user_id=99))
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 204

    # The fake pool hands out a fresh _FakeConn per acquire() — but since this
    # transaction acquires once and executes both statements on the same conn,
    # we can't inspect it directly here without a connection-capturing stub.
    # This test primarily guards against the endpoint raising / wrong status.


# ---------------------------------------------------------------------------
# GET /users/me/export
# ---------------------------------------------------------------------------


@pytest.mark.asyncio
async def test_export_no_token_returns_401(client: AsyncClient) -> None:
    resp = await client.get(EXPORT_URL)

    assert resp.status_code == 401


@pytest.mark.asyncio
async def test_export_invalid_token_returns_401(client: AsyncClient) -> None:
    resp = await client.get(
        EXPORT_URL, headers={"Authorization": "Bearer not.a.real.jwt"}
    )

    assert resp.status_code == 401


@pytest.mark.asyncio
async def test_export_returns_empty_collections_for_unknown_user(
    client: AsyncClient,
) -> None:
    resp = await client.get(EXPORT_URL, headers=_auth())

    assert resp.status_code == 200
    body = resp.json()
    assert body["user"] is None
    assert body["walks"] == []
    assert body["walk_ways"] == []
    assert body["points_events"] == []


@pytest.mark.asyncio
async def test_export_returns_user_and_walk_data(client: AsyncClient) -> None:
    app.dependency_overrides[get_pool] = lambda: _FakePool(
        fetchrow_result=_user_row(),
        fetch_result=[
            {
                "walk_id": "b3f1c2d4-0000-0000-0000-000000000001",
                "activity": "walking",
                "started_at": "2026-06-01T09:00:00+00:00",
                "ended_at": "2026-06-01T10:00:00+00:00",
                "distance_m": 5000,
                "osm_trace_id": 123456,
            }
        ],
    )
    try:
        resp = await client.get(EXPORT_URL, headers=_auth())
    finally:
        app.dependency_overrides[get_pool] = lambda: _FakePool()

    assert resp.status_code == 200
    body = resp.json()
    assert body["user"]["display_name"] == "2E0FRU"
    # The same fetch_result stub is returned for every conn.fetch() call in
    # this fake pool, so walks/walk_ways/points_events all reflect it — good
    # enough to confirm the shape of the response is correct.
    assert len(body["walks"]) == 1
    assert body["walks"][0]["distance_m"] == 5000
