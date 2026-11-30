"""Tests for scripts/refresh_osm_ways.sh (Overpass option B, step 4).

They run the real script against a throwaway Postgres, so they are skipped
unless MOROW_TEST_PG_DSN is set. They empty `osm_ways` in that database.
MOROW_TEST_PG_TOOLS may name a command prefix for psql/pg_dump/pg_restore when
they aren't installed, e.g. on the UM700 with the dev container running:

    MOROW_TEST_PG_DSN=postgresql://morow:morow_test_local@localhost:5433/morow_dev \\
    MOROW_TEST_PG_TOOLS="docker run --rm -i --network host postgres:15" \\
    .venv/bin/python -m pytest tests/test_refresh_osm_ways.py -v
"""

import os
import shlex
import shutil
import subprocess
from pathlib import Path

import pytest

_DSN = os.environ.get("MOROW_TEST_PG_DSN")
_TOOLS = os.environ.get("MOROW_TEST_PG_TOOLS", "")
_SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "refresh_osm_ways.sh"

pytestmark = pytest.mark.skipif(
    not _DSN or (not _TOOLS and not shutil.which("pg_restore")),
    reason="set MOROW_TEST_PG_DSN (and pg tools) to run against Postgres",
)


def _tool(name: str) -> list[str]:
    return [*shlex.split(_TOOLS), name]


def _sql(query: str) -> str:
    out = subprocess.run(
        [
            *_tool("psql"),
            _DSN,
            "-X",
            "-q",
            "-At",
            "-v",
            "ON_ERROR_STOP=1",
            "-c",
            "SET client_min_messages TO warning",
            "-c",
            query,
        ],
        capture_output=True,
        text=True,
        check=True,
    )
    return out.stdout.strip()


def _fill(table: str, ids: range) -> None:
    _sql(
        f'INSERT INTO {table} SELECT i, \'{{"highway":"footway"}}\', '
        '\'[{"lat":51.4,"lon":-2.2}]\', -2.2, 51.4, -2.2, 51.4 '
        f"FROM unnest(ARRAY[{','.join(map(str, ids))}]) AS i"
    )


def _make_dump(path: Path, ids: range, comment: str | None = None) -> Path:
    """A pg_dump -Fc of osm_ways_new, laid out as build_osm_ways_dump.py makes it."""
    _sql(
        "DROP TABLE IF EXISTS osm_ways_new; CREATE TABLE osm_ways_new ("
        "osm_way_id bigint PRIMARY KEY, tags jsonb NOT NULL, geometry jsonb NOT NULL, "
        "min_lon double precision NOT NULL, min_lat double precision NOT NULL, "
        "max_lon double precision NOT NULL, max_lat double precision NOT NULL)"
    )
    _fill("osm_ways_new", ids)
    _sql(
        "CREATE INDEX osm_ways_new_box ON osm_ways_new USING gist "
        "(box(point(min_lon, min_lat), point(max_lon, max_lat)))"
    )
    if comment:
        _sql(f"COMMENT ON TABLE osm_ways_new IS '{comment}'")
    with path.open("wb") as out:
        subprocess.run(
            [*_tool("pg_dump"), _DSN, "-Fc", "-t", "osm_ways_new"],
            stdout=out,
            check=True,
        )
    _sql("DROP TABLE osm_ways_new")
    return path


def _run(dump: Path, *args: str) -> subprocess.CompletedProcess:
    env = {
        **os.environ,
        "DATABASE_URL": _DSN,
        "PSQL": " ".join(_tool("psql")),
        "PG_RESTORE": " ".join(_tool("pg_restore")),
    }
    return subprocess.run(
        ["bash", str(_SCRIPT), "--min-free-mb", "1", *args, str(dump)],
        capture_output=True,
        text=True,
        env=env,
    )


@pytest.fixture(autouse=True)
def _clean_tables():
    _sql(
        "DROP TABLE IF EXISTS osm_ways_new; DROP TABLE IF EXISTS osm_ways_old; "
        "TRUNCATE osm_ways; COMMENT ON TABLE osm_ways IS NULL"
    )
    yield
    _sql(
        "DROP TABLE IF EXISTS osm_ways_new; DROP TABLE IF EXISTS osm_ways_old; "
        "TRUNCATE osm_ways; COMMENT ON TABLE osm_ways IS NULL"
    )


def _ids() -> list[int]:
    return [int(i) for i in _sql("SELECT osm_way_id FROM osm_ways ORDER BY 1").split()]


def test_swaps_the_new_table_into_place(tmp_path):
    _fill("osm_ways", range(1, 11))
    dump = _make_dump(
        tmp_path / "w.dump", range(101, 111), "extract_date=2026-11-29T21:21:19Z"
    )

    result = _run(dump)

    assert result.returncode == 0, result.stderr
    assert _ids() == list(range(101, 111))
    assert "extract date: 2026-11-29T21:21:19Z" in result.stdout
    assert _sql("SELECT obj_description('osm_ways'::regclass, 'pg_class')") == (
        "extract_date=2026-11-29T21:21:19Z"
    )
    indexes = _sql(
        "SELECT indexname FROM pg_indexes WHERE tablename LIKE 'osm_ways%' ORDER BY 1"
    ).split()
    assert indexes == ["osm_ways_box", "osm_ways_pkey"]
    assert (
        _sql("SELECT to_regclass('osm_ways_new'), to_regclass('osm_ways_old')") == "|"
    )
    assert not dump.exists()


def test_first_load_into_an_empty_table(tmp_path):
    dump = _make_dump(tmp_path / "w.dump", range(1, 4))

    result = _run(dump, "--keep-dump")

    assert result.returncode == 0, result.stderr
    assert _ids() == [1, 2, 3]
    assert "extract date: unknown" in result.stdout
    assert dump.exists()


def test_refuses_a_much_smaller_table(tmp_path):
    _fill("osm_ways", range(1, 11))
    dump = _make_dump(tmp_path / "w.dump", range(101, 109))  # 8 of 10 = 80%

    result = _run(dump)

    assert result.returncode != 0
    assert "under 90%" in result.stderr
    assert _ids() == list(range(1, 11))
    assert _sql("SELECT to_regclass('osm_ways_new')") == ""
    assert dump.exists()


def test_refuses_to_start_without_enough_disk(tmp_path):
    _fill("osm_ways", range(1, 3))
    dump = _make_dump(tmp_path / "w.dump", range(101, 103))

    result = _run(dump, "--min-free-mb", "999999999")

    assert result.returncode != 0
    assert "too little free disk" in result.stderr
    assert _ids() == [1, 2]
    assert dump.exists()


def test_refuses_a_file_that_is_not_a_dump(tmp_path):
    _fill("osm_ways", range(1, 3))
    dump = tmp_path / "w.dump"
    dump.write_text("not a dump")

    result = _run(dump)

    assert result.returncode != 0
    assert "cannot read the dump" in result.stderr
    assert _ids() == [1, 2]
    assert dump.exists()
