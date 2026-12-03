"""Tests for services/overpass_service.py.

_build_query() is a pure function tested directly, same convention as
every ingest_*.py script's own tests for _bbox()/_prow_ref(). Retry and
cache behaviour (added 2026-09-21) are exercised here too, unlike before
when fetch_prow_ways() was a thin wrapper covered only indirectly via the
router's tests — it now has real logic worth pinning down directly. The
fallback server, time budget and stale cache (2026-10-24) replaced the
same-server retry, so those tests were rewritten rather than kept.
"""

from unittest.mock import AsyncMock, MagicMock, patch

import httpx
import pytest
from fastapi import HTTPException

from app.config import get_settings
from app.services import overpass_service
from app.services.overpass_service import _build_query, fetch_prow_ways

_BBOX = {"min_lon": -2.2, "min_lat": 51.4, "max_lon": -2.0, "max_lat": 51.5}
_OVERPASS_RESPONSE = {"elements": [{"type": "way", "id": 1}]}
_STALE_RESPONSE = {"elements": [{"type": "way", "id": 2}]}
_CACHE_KEY = overpass_service._snap_bbox(**_BBOX)[0]
_PATCH_CLIENT = "app.services.overpass_service.httpx.AsyncClient"
# Captured before the autouse fixture below replaces them for each test.
_REAL_DB_LOAD = overpass_service._db_load
_REAL_DB_STORE = overpass_service._db_store


@pytest.fixture(autouse=True)
def _clear_cache() -> None:
    # The cache is a module-level dict so it survives across tests unless
    # cleared — every test starts and ends with a clean slate.
    overpass_service._cache.clear()
    yield
    overpass_service._cache.clear()


@pytest.fixture(autouse=True)
def _db() -> dict[str, AsyncMock]:
    # No real database in these tests: an empty database cache by default,
    # and writes recorded. Tests that need a database hit override these.
    db_load = AsyncMock(return_value=None)
    db_store = AsyncMock()
    with (
        patch.object(overpass_service, "_db_load", db_load),
        patch.object(overpass_service, "_db_store", db_store),
    ):
        yield {"load": db_load, "store": db_store}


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


@pytest.fixture(autouse=True)
def _overpass_route_only(monkeypatch: pytest.MonkeyPatch) -> None:
    # These tests cover the Overpass route; the osm_ways table route has its
    # own tests (test_osm_ways_service.py). Without this, its clock and
    # database reads would interfere with the faked clock here.
    async def no_table(*box: float) -> None:
        return None

    monkeypatch.setattr(overpass_service, "answer_from_table", no_table)


def _posted_urls(client: MagicMock) -> list[str]:
    return [call.args[0] for call in client.post.await_args_list]


def _seed_cache(age_seconds: float, body: dict) -> None:
    # Seeded directly with a past fetch time, rather than sleeping in the
    # test for real — same technique as freezing a clock, without adding a
    # new time-mocking dependency.
    overpass_service._cache[_CACHE_KEY] = (
        overpass_service.time.monotonic() - age_seconds,
        body,
    )


@pytest.mark.asyncio
async def test_succeeds_on_first_attempt_without_trying_the_fallback() -> None:
    client = _mock_client([httpx.Response(200, json=_OVERPASS_RESPONSE)])
    with patch(_PATCH_CLIENT, return_value=client):
        result = await fetch_prow_ways(**_BBOX)

    assert result == _OVERPASS_RESPONSE
    assert _posted_urls(client) == [get_settings().overpass_url]


@pytest.mark.asyncio
async def test_falls_back_to_second_server_after_a_network_error() -> None:
    client = _mock_client(
        [
            httpx.RequestError("connection reset"),
            httpx.Response(200, json=_OVERPASS_RESPONSE),
        ]
    )
    with patch(_PATCH_CLIENT, return_value=client):
        result = await fetch_prow_ways(**_BBOX)

    assert result == _OVERPASS_RESPONSE
    settings = get_settings()
    assert _posted_urls(client) == [
        settings.overpass_url,
        settings.overpass_fallback_url,
    ]


@pytest.mark.asyncio
async def test_falls_back_to_second_server_when_primary_is_busy() -> None:
    # 504 is what overpass-api.de returned when at capacity on 2026-10-17.
    client = _mock_client(
        [httpx.Response(504), httpx.Response(200, json=_OVERPASS_RESPONSE)]
    )
    with patch(_PATCH_CLIENT, return_value=client):
        result = await fetch_prow_ways(**_BBOX)

    assert result == _OVERPASS_RESPONSE
    assert client.post.await_count == 2


@pytest.mark.asyncio
async def test_raises_502_unreachable_when_both_servers_have_network_errors() -> None:
    client = _mock_client(
        [httpx.RequestError("timeout"), httpx.RequestError("timeout")]
    )
    with (
        patch(_PATCH_CLIENT, return_value=client),
        pytest.raises(HTTPException) as exc_info,
    ):
        await fetch_prow_ways(**_BBOX)

    assert exc_info.value.status_code == 502
    assert exc_info.value.detail == "overpass_unreachable"
    assert client.post.await_count == 2


@pytest.mark.asyncio
async def test_raises_502_error_when_both_servers_return_non_200() -> None:
    client = _mock_client([httpx.Response(429), httpx.Response(500)])
    with (
        patch(_PATCH_CLIENT, return_value=client),
        pytest.raises(HTTPException) as exc_info,
    ):
        await fetch_prow_ways(**_BBOX)

    assert exc_info.value.status_code == 502
    assert exc_info.value.detail == "overpass_error"
    assert client.post.await_count == 2


@pytest.mark.asyncio
async def test_each_attempt_timeout_fits_inside_the_total_budget() -> None:
    client = _mock_client(
        [httpx.RequestError("timeout"), httpx.Response(200, json=_OVERPASS_RESPONSE)]
    )
    with patch(_PATCH_CLIENT, return_value=client) as client_cls:
        await fetch_prow_ways(**_BBOX)

    timeouts = [call.kwargs["timeout"] for call in client_cls.call_args_list]
    assert len(timeouts) == 2
    assert all(t <= overpass_service._ATTEMPT_TIMEOUT_SECONDS for t in timeouts)
    assert sum(timeouts) <= overpass_service._TOTAL_BUDGET_SECONDS
    # And the budget itself must stay under nginx's proxy_read_timeout.
    assert overpass_service._TOTAL_BUDGET_SECONDS < 60


@pytest.mark.asyncio
async def test_skips_the_fallback_when_the_budget_is_used_up() -> None:
    client = _mock_client([httpx.RequestError("timeout")])
    # The primary attempt "takes" the whole budget: the clock reads 0 at the
    # start, then far past the deadline by the time the fallback would start.
    clock = iter([0.0, 0.0, 1000.0, 1000.0])
    with (
        patch(_PATCH_CLIENT, return_value=client),
        patch(
            "app.services.overpass_service.time.monotonic",
            side_effect=lambda: next(clock),
        ),
        pytest.raises(HTTPException),
    ):
        await fetch_prow_ways(**_BBOX)

    assert client.post.await_count == 1


@pytest.mark.asyncio
async def test_second_call_with_same_bbox_is_served_from_cache() -> None:
    client = _mock_client([httpx.Response(200, json=_OVERPASS_RESPONSE)])
    with patch(_PATCH_CLIENT, return_value=client):
        first = await fetch_prow_ways(**_BBOX)
        second = await fetch_prow_ways(**_BBOX)

    assert first == second == _OVERPASS_RESPONSE
    # Only the first call should have reached the (mocked) network.
    assert client.post.await_count == 1


@pytest.mark.asyncio
async def test_cache_entry_older_than_fresh_window_triggers_a_fresh_fetch() -> None:
    _seed_cache(overpass_service._CACHE_FRESH_SECONDS + 1, _STALE_RESPONSE)
    client = _mock_client([httpx.Response(200, json=_OVERPASS_RESPONSE)])
    with patch(_PATCH_CLIENT, return_value=client):
        result = await fetch_prow_ways(**_BBOX)

    assert result == _OVERPASS_RESPONSE
    assert client.post.await_count == 1
    # The new answer replaces the old one in the cache.
    assert overpass_service._cache[_CACHE_KEY][1] == _OVERPASS_RESPONSE


@pytest.mark.asyncio
async def test_serves_stale_cache_when_every_server_fails() -> None:
    _seed_cache(3600, _STALE_RESPONSE)  # an hour old: stale but usable
    client = _mock_client([httpx.Response(504), httpx.RequestError("timeout")])
    with patch(_PATCH_CLIENT, return_value=client):
        result = await fetch_prow_ways(**_BBOX)

    assert result == _STALE_RESPONSE
    assert client.post.await_count == 2


@pytest.mark.asyncio
async def test_does_not_serve_cache_older_than_the_stale_window() -> None:
    _seed_cache(overpass_service._CACHE_STALE_SECONDS + 1, _STALE_RESPONSE)
    client = _mock_client([httpx.Response(504), httpx.Response(504)])
    with (
        patch(_PATCH_CLIENT, return_value=client),
        pytest.raises(HTTPException) as exc_info,
    ):
        await fetch_prow_ways(**_BBOX)

    assert exc_info.value.status_code == 502


def test_cache_is_capped_and_drops_the_oldest_entry_first() -> None:
    now = 1_000_000.0
    cap = overpass_service._CACHE_MAX_ENTRIES
    for i in range(cap + 1):
        overpass_service._store_in_cache((i, 0, 0, 0), now, {})

    assert len(overpass_service._cache) == cap
    assert (0, 0, 0, 0) not in overpass_service._cache
    assert (cap, 0, 0, 0) in overpass_service._cache


# --- Grid snapping and the database cache (2026-10-26) ---

_APP_SIZED = {
    "min_lon": -2.008,
    "min_lat": 51.332,
    "max_lon": -1.972,
    "max_lat": 51.368,
}


@pytest.mark.parametrize(
    "bbox",
    [
        _BBOX,
        _APP_SIZED,
        {"min_lon": 0.0011, "min_lat": 50.0, "max_lon": 0.0371, "max_lat": 50.036},
        {
            "min_lon": -5.7177,
            "min_lat": 49.9599,
            "max_lon": -5.6817,
            "max_lat": 49.9959,
        },
    ],
)
def test_snapped_box_contains_the_requested_box(bbox: dict) -> None:
    _, (min_lon, min_lat, max_lon, max_lat) = overpass_service._snap_bbox(**bbox)
    assert min_lon <= bbox["min_lon"]
    assert min_lat <= bbox["min_lat"]
    assert max_lon >= bbox["max_lon"]
    assert max_lat >= bbox["max_lat"]


def test_app_sized_request_snaps_to_a_box_0_05_degrees_across() -> None:
    _, (min_lon, min_lat, max_lon, max_lat) = overpass_service._snap_bbox(**_APP_SIZED)
    assert max_lon - min_lon == pytest.approx(0.05)
    assert max_lat - min_lat == pytest.approx(0.05)


def test_requests_a_few_metres_apart_share_a_cache_key() -> None:
    # Exactly what the old exact-box key got wrong: the phone moving a
    # little gave a new key every time, so nothing was ever reused.
    moved = {k: v + 0.001 for k, v in _APP_SIZED.items()}
    assert (
        overpass_service._snap_bbox(**moved)[0]
        == (overpass_service._snap_bbox(**_APP_SIZED)[0])
    )


@pytest.mark.asyncio
async def test_queries_overpass_with_the_snapped_box() -> None:
    client = _mock_client([httpx.Response(200, json=_OVERPASS_RESPONSE)])
    with patch(_PATCH_CLIENT, return_value=client):
        await fetch_prow_ways(**_APP_SIZED)

    sent = client.post.await_args.kwargs["content"]
    assert "(51.325,-2.015,51.375,-1.965)" in sent


@pytest.mark.asyncio
async def test_a_successful_answer_is_saved_to_the_database(
    _db: dict[str, AsyncMock],
) -> None:
    client = _mock_client([httpx.Response(200, json=_OVERPASS_RESPONSE)])
    with patch(_PATCH_CLIENT, return_value=client):
        await fetch_prow_ways(**_BBOX)

    _db["store"].assert_awaited_once_with(_CACHE_KEY, _OVERPASS_RESPONSE)


@pytest.mark.asyncio
async def test_a_fresh_database_answer_is_served_without_asking_overpass(
    _db: dict[str, AsyncMock],
) -> None:
    _db["load"].return_value = (60.0, _STALE_RESPONSE)
    client = _mock_client([])
    with patch(_PATCH_CLIENT, return_value=client):
        result = await fetch_prow_ways(**_BBOX)

    assert result == _STALE_RESPONSE
    assert client.post.await_count == 0


@pytest.mark.asyncio
async def test_a_stale_database_answer_is_served_when_every_server_fails(
    _db: dict[str, AsyncMock],
) -> None:
    # Two days old: past the fresh window, so Overpass is tried first.
    _db["load"].return_value = (2 * 86400.0, _STALE_RESPONSE)
    client = _mock_client([httpx.Response(504), httpx.RequestError("timeout")])
    with patch(_PATCH_CLIENT, return_value=client):
        result = await fetch_prow_ways(**_BBOX)

    assert result == _STALE_RESPONSE
    assert client.post.await_count == 2


@pytest.mark.asyncio
async def test_database_errors_are_logged_not_raised() -> None:
    # The real functions this time, not the fixture's fakes.
    failing = AsyncMock(side_effect=OSError("database down"))
    with patch.object(overpass_service, "get_pool", failing):
        assert await _REAL_DB_LOAD(_CACHE_KEY) is None
        await _REAL_DB_STORE(_CACHE_KEY, _OVERPASS_RESPONSE)


@pytest.mark.asyncio
async def test_each_answer_logs_its_source(caplog: pytest.LogCaptureFixture) -> None:
    # The option B design (section 6) counts answers by source in the
    # server log: one "prow-ways source=..." line per answer.
    caplog.set_level("INFO", logger=overpass_service.__name__)
    client = _mock_client([httpx.Response(200, json=_OVERPASS_RESPONSE)])
    with patch(_PATCH_CLIENT, return_value=client):
        await fetch_prow_ways(**_BBOX)
        await fetch_prow_ways(**_BBOX)

    sources = [r.getMessage() for r in caplog.records if "source=" in r.getMessage()]
    assert sources[0].startswith("prow-ways source=overpass")
    assert sources[1] == "prow-ways source=cache"


@pytest.mark.asyncio
async def test_a_stale_answer_logs_source_stale(
    caplog: pytest.LogCaptureFixture,
) -> None:
    _seed_cache(3600, _STALE_RESPONSE)
    client = _mock_client([httpx.Response(504), httpx.RequestError("timeout")])
    with patch(_PATCH_CLIENT, return_value=client):
        await fetch_prow_ways(**_BBOX)

    assert any("prow-ways source=stale" in r.getMessage() for r in caplog.records)


def test_app_loggers_keep_info_lines() -> None:
    # Uvicorn's --log-level covers only its own loggers; app.main sets
    # ours to INFO so "source=table" lines reach the journal.
    import logging

    import app.main  # noqa: F401

    assert logging.getLogger(overpass_service.__name__).getEffectiveLevel() == (
        logging.INFO
    )
