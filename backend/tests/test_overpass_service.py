"""Tests for services/overpass_service.py.

_build_query() is a pure function tested directly, same convention as
every ingest_*.py script's own tests for _bbox()/_prow_ref(). Retry and
cache behaviour (added 2026-09-21) are exercised here too, unlike before
when fetch_prow_ways() was a thin wrapper covered only indirectly via the
router's tests — it now has real logic worth pinning down directly.
"""

from unittest.mock import AsyncMock, MagicMock, patch

import httpx
import pytest
from fastapi import HTTPException

from app.services import overpass_service
from app.services.overpass_service import _build_query, fetch_prow_ways

_BBOX = {"min_lon": -2.2, "min_lat": 51.4, "max_lon": -2.0, "max_lat": 51.5}
_OVERPASS_RESPONSE = {"elements": [{"type": "way", "id": 1}]}


@pytest.fixture(autouse=True)
def _clear_cache() -> None:
    # The cache is a module-level dict so it survives across tests unless
    # cleared — every test starts and ends with a clean slate.
    overpass_service._cache.clear()
    yield
    overpass_service._cache.clear()


def _mock_client(responses: list[httpx.Response | Exception]) -> MagicMock:
    """A mock httpx.AsyncClient whose .post() returns/raises in sequence."""
    post = AsyncMock(side_effect=responses)
    client = MagicMock()
    client.post = post
    client.__aenter__ = AsyncMock(return_value=client)
    client.__aexit__ = AsyncMock(return_value=False)
    return client


def test_build_query_uses_lat_lon_bbox_order() -> None:
    # Overpass bbox order is south,west,north,east — i.e. lat,lon,lat,lon,
    # not lon,lat,lon,lat. A swapped order would silently return the wrong
    # (or empty) area rather than erroring, so this is worth pinning down
    # explicitly rather than trusting the query string by eye.
    query = _build_query(min_lon=-2.2, min_lat=51.4, max_lon=-2.0, max_lat=51.5)
    assert "(51.4,-2.2,51.5,-2.0)" in query


def test_build_query_covers_all_five_designations_plus_prow_ref_and_highway() -> None:
    query = _build_query(min_lon=-2.2, min_lat=51.4, max_lon=-2.0, max_lat=51.5)
    assert 'way["designation"="public_footpath"]' in query
    assert 'way["designation"="public_bridleway"]' in query
    assert 'way["designation"="byway_open_to_all_traffic"]' in query
    assert 'way["designation"="restricted_byway"]' in query
    assert 'way["designation"="public_cycleway"]' in query
    assert 'way["prow_ref"]' in query
    assert 'way["highway"~"^(footway|footpath|bridleway|cycleway)$"]' in query


def test_build_query_requests_geometry_and_json_output() -> None:
    query = _build_query(min_lon=-2.2, min_lat=51.4, max_lon=-2.0, max_lat=51.5)
    assert "[out:json]" in query
    assert "out geom;" in query


@pytest.mark.asyncio
async def test_succeeds_on_first_attempt() -> None:
    client = _mock_client([httpx.Response(200, json=_OVERPASS_RESPONSE)])
    with (
        patch("app.services.overpass_service.httpx.AsyncClient", return_value=client),
        patch("app.services.overpass_service.asyncio.sleep", new=AsyncMock()) as sleep,
    ):
        result = await fetch_prow_ways(**_BBOX)

    assert result == _OVERPASS_RESPONSE
    assert client.post.await_count == 1
    sleep.assert_not_awaited()


@pytest.mark.asyncio
async def test_retries_once_after_a_transient_network_error_then_succeeds() -> None:
    client = _mock_client(
        [
            httpx.RequestError("connection reset"),
            httpx.Response(200, json=_OVERPASS_RESPONSE),
        ]
    )
    with (
        patch("app.services.overpass_service.httpx.AsyncClient", return_value=client),
        patch("app.services.overpass_service.asyncio.sleep", new=AsyncMock()) as sleep,
    ):
        result = await fetch_prow_ways(**_BBOX)

    assert result == _OVERPASS_RESPONSE
    assert client.post.await_count == 2
    sleep.assert_awaited_once()


@pytest.mark.asyncio
async def test_raises_502_after_both_attempts_fail_with_network_errors() -> None:
    client = _mock_client(
        [httpx.RequestError("timeout"), httpx.RequestError("timeout")]
    )
    with (
        patch("app.services.overpass_service.httpx.AsyncClient", return_value=client),
        patch("app.services.overpass_service.asyncio.sleep", new=AsyncMock()),
        pytest.raises(HTTPException) as exc_info,
    ):
        await fetch_prow_ways(**_BBOX)

    assert exc_info.value.status_code == 502
    assert client.post.await_count == 2


@pytest.mark.asyncio
async def test_raises_502_after_retry_when_overpass_returns_non_200() -> None:
    client = _mock_client(
        [httpx.Response(429), httpx.Response(429)],
    )
    with (
        patch("app.services.overpass_service.httpx.AsyncClient", return_value=client),
        patch("app.services.overpass_service.asyncio.sleep", new=AsyncMock()),
        pytest.raises(HTTPException) as exc_info,
    ):
        await fetch_prow_ways(**_BBOX)

    assert exc_info.value.status_code == 502
    assert client.post.await_count == 2


@pytest.mark.asyncio
async def test_second_call_with_same_bbox_is_served_from_cache() -> None:
    client = _mock_client([httpx.Response(200, json=_OVERPASS_RESPONSE)])
    with (
        patch("app.services.overpass_service.httpx.AsyncClient", return_value=client),
        patch("app.services.overpass_service.asyncio.sleep", new=AsyncMock()),
    ):
        first = await fetch_prow_ways(**_BBOX)
        second = await fetch_prow_ways(**_BBOX)

    assert first == second == _OVERPASS_RESPONSE
    # Only the first call should have reached the (mocked) network.
    assert client.post.await_count == 1


@pytest.mark.asyncio
async def test_expired_cache_entry_triggers_a_fresh_fetch() -> None:
    stale_response = {"elements": [{"type": "way", "id": 2}]}
    client = _mock_client([httpx.Response(200, json=_OVERPASS_RESPONSE)])
    with (
        patch("app.services.overpass_service.httpx.AsyncClient", return_value=client),
        patch("app.services.overpass_service.asyncio.sleep", new=AsyncMock()),
    ):
        cache_key = (
            round(_BBOX["min_lon"], 5),
            round(_BBOX["min_lat"], 5),
            round(_BBOX["max_lon"], 5),
            round(_BBOX["max_lat"], 5),
        )
        # Seed an already-expired entry directly, rather than sleeping in
        # the test for real — same technique as freezing a clock, without
        # adding a new time-mocking dependency for one test.
        overpass_service._cache[cache_key] = (0.0, stale_response)

        result = await fetch_prow_ways(**_BBOX)

    assert result == _OVERPASS_RESPONSE
    assert client.post.await_count == 1
