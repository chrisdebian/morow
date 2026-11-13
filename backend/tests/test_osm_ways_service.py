"""Tests for answering /prow-ways from the osm_ways table (option B, step 3)."""

import json
import os

import pytest

from app.services import osm_ways_service as svc
from app.services import overpass_service


class _Pool:
    def __init__(self, has_data=True, row=None, error=None):
        self.has_data, self.row, self.error = has_data, row, error
        self.calls = 0

    async def fetchval(self, query, *args):
        if self.error:
            raise self.error
        return self.has_data

    async def fetchrow(self, query, *args):
        self.calls += 1
        if self.error:
            raise self.error
        return self.row


@pytest.fixture(autouse=True)
def _reset_has_data():
    svc._has_data = None
    yield
    svc._has_data = None


def _use_pool(monkeypatch, pool):
    async def get_pool():
        return pool

    monkeypatch.setattr(svc, "get_pool", get_pool)


CORSHAM = (-2.22, 51.41, -2.16, 51.45)


@pytest.mark.parametrize(
    ("name", "box", "inside"),
    [
        ("Corsham", CORSHAM, True),
        ("Isles of Scilly", (-6.35, 49.9, -6.28, 49.95), True),
        ("Lerwick", (-1.2, 60.13, -1.12, 60.17), True),
        ("Stornoway", (-6.42, 58.19, -6.35, 58.23), True),
        ("Belfast", (-5.98, 54.58, -5.9, 54.62), False),
        ("Douglas, Isle of Man", (-4.5, 54.13, -4.44, 54.17), False),
        ("Dublin", (-6.3, 53.33, -6.22, 53.37), False),
        ("Malin Head, Donegal", (-7.4, 55.36, -7.33, 55.4), False),
        ("Jersey", (-2.15, 49.17, -2.08, 49.21), False),
        ("straddling the edge of the area", (1.75, 52.6, 1.85, 52.7), False),
    ],
)
def test_imported_area(name, box, inside):
    assert svc.in_imported_area(*box) is inside, name


async def test_outside_the_area_never_touches_the_database(monkeypatch):
    pool = _Pool()
    _use_pool(monkeypatch, pool)

    assert await svc.answer_from_table(-5.98, 54.58, -5.9, 54.62) is None
    assert pool.calls == 0


async def test_empty_table_means_use_overpass(monkeypatch):
    pool = _Pool(has_data=False)
    _use_pool(monkeypatch, pool)

    assert await svc.answer_from_table(*CORSHAM) is None
    assert pool.calls == 0


async def test_database_error_means_use_overpass(monkeypatch):
    _use_pool(monkeypatch, _Pool(error=RuntimeError("db down")))

    assert await svc.answer_from_table(*CORSHAM) is None


async def test_returns_the_table_answer(monkeypatch):
    body = {"elements": [{"type": "way", "id": 1, "tags": {}, "geometry": []}]}
    _use_pool(monkeypatch, _Pool(row={"n": 1, "body": json.dumps(body)}))

    assert await svc.answer_from_table(*CORSHAM) == body


async def test_an_empty_answer_inside_the_area_is_real(monkeypatch):
    # An empty moor: no paths is an answer, not a reason to ask Overpass.
    _use_pool(monkeypatch, _Pool(row={"n": 0, "body": '{"elements": []}'}))

    assert await svc.answer_from_table(*CORSHAM) == {"elements": []}


async def test_logs_when_the_limit_is_reached(monkeypatch, caplog):
    _use_pool(
        monkeypatch,
        _Pool(row={"n": svc.MAX_WAYS + 1, "body": '{"elements": []}'}),
    )

    await svc.answer_from_table(*CORSHAM)

    assert "limit" in caplog.text


async def test_fetch_prow_ways_uses_the_table_without_calling_overpass(monkeypatch):
    body = {"elements": []}

    async def from_table(*box):
        return body

    def no_overpass(*args, **kwargs):
        raise AssertionError("Overpass must not be called")

    monkeypatch.setattr(overpass_service, "answer_from_table", from_table)
    monkeypatch.setattr(overpass_service.httpx, "AsyncClient", no_overpass)
    overpass_service._cache.clear()

    assert await overpass_service.fetch_prow_ways(*CORSHAM) == body


# --- The real SQL, against a Postgres you choose (skipped otherwise) -------
# e.g. MOROW_TEST_PG_DSN=postgresql://morow:morow_test_local@localhost:5433/morow_dev
# Works in a throwaway schema, so it never touches real tables.

_DSN = os.environ.get("MOROW_TEST_PG_DSN")


@pytest.mark.skipif(not _DSN, reason="set MOROW_TEST_PG_DSN to run against Postgres")
async def test_answer_sql_against_real_postgres():
    import asyncpg

    conn = await asyncpg.connect(_DSN)
    try:
        await conn.execute("DROP SCHEMA IF EXISTS osm_ways_test CASCADE")
        await conn.execute("CREATE SCHEMA osm_ways_test")
        await conn.execute("SET search_path TO osm_ways_test")
        await conn.execute(
            "CREATE TABLE osm_ways (osm_way_id bigint PRIMARY KEY, tags jsonb NOT NULL,"
            " geometry jsonb NOT NULL, min_lon float8 NOT NULL, min_lat float8 NOT NULL,"
            " max_lon float8 NOT NULL, max_lat float8 NOT NULL)"
        )
        rows = [
            (1, {"highway": "footway"}, -2.20, 51.42),
            (2, {"designation": "public_footpath"}, -2.19, 51.43),
            (3, {"prow_ref": "CORS 1"}, -2.18, 51.43),
            (4, {"highway": "footway"}, 0.5, 52.0),  # far away
        ]
        for way_id, tags, lon, lat in rows:
            geometry = [{"lat": lat, "lon": lon}, {"lat": lat + 0.001, "lon": lon}]
            await conn.execute(
                "INSERT INTO osm_ways VALUES ($1, $2::jsonb, $3::jsonb, $4, $5, $4, $6)",
                way_id,
                json.dumps(tags),
                json.dumps(geometry),
                lon,
                lat,
                lat + 0.001,
            )

        row = await conn.fetchrow(svc._ANSWER_SQL, *CORSHAM, svc.MAX_WAYS)
        elements = json.loads(row["body"])["elements"]
        assert row["n"] == 3
        assert {e["id"] for e in elements} == {1, 2, 3}
        first = elements[0]
        assert set(first) == {"type", "id", "tags", "geometry"}
        assert first["type"] == "way"
        assert set(first["geometry"][0]) == {"lat", "lon"}

        # The limit keeps PRoW-tagged ways first.
        row = await conn.fetchrow(svc._ANSWER_SQL, *CORSHAM, 2)
        kept = json.loads(row["body"])["elements"]
        assert row["n"] == 3
        assert {e["id"] for e in kept} == {2, 3}
    finally:
        await conn.execute("DROP SCHEMA IF EXISTS osm_ways_test CASCADE")
        await conn.close()
