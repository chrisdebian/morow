"""Tests for scripts/ingest_shropshire.py's pure transformation logic.

No network, database, or filesystem access — normalise()/_bbox() operate on plain
dicts and coordinate tuples. (read_shapefile_zip()/ingest() aren't covered here, same
as ingest_wiltshire.py's fetch_all_features()/ingest() — those need a real file/DB.)
"""

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.ingest_shropshire import ROUTE_STATUS_TO_DESIGNATION, _bbox, normalise


def _record(route_code: str, path_code: str, route_status: str) -> dict:
    return {
        "GmlID": "",  # always empty in the real data — deliberately not used as source_id
        "RouteCode": route_code,
        "PathCode": path_code,
        "RouteStatu": route_status,
        "Status": "1",
    }


def test_route_status_covers_all_four_shropshire_values() -> None:
    assert ROUTE_STATUS_TO_DESIGNATION["Footpath"] == "public_footpath"
    assert ROUTE_STATUS_TO_DESIGNATION["Bridleway"] == "public_bridleway"
    assert ROUTE_STATUS_TO_DESIGNATION["Restricted Byway"] == "restricted_byway"
    assert ROUTE_STATUS_TO_DESIGNATION["BOAT"] == "byway_open_to_all_traffic"


def test_bbox_across_multiple_points() -> None:
    points = [(-2.10, 51.46), (-2.11, 51.47), (-2.09, 51.45), (-2.12, 51.48)]
    min_lon, min_lat, max_lon, max_lat = _bbox(points)
    assert min_lon == -2.12
    assert min_lat == 51.45
    assert max_lon == -2.09
    assert max_lat == 51.48


def test_normalise_reprojects_bng_to_wgs84() -> None:
    # A real Shrewsbury-area BNG point (~349000, 312000) — expected WGS84 value
    # computed directly via pyproj, not guessed, so this proves the actual
    # transform, not just "some numbers came out".
    record = _record("0000/1/1", "0000/1", "Footpath")

    row = normalise(record, [(349000.0, 312000.0)])

    assert row is not None
    lon, lat = row["geometry_json"][0][0]
    assert lon == pytest.approx(-2.756198, abs=1e-5)
    assert lat == pytest.approx(52.703256, abs=1e-5)


def test_normalise_maps_fields_correctly() -> None:
    record = _record("0000/1/1", "0000/1", "Footpath")

    row = normalise(record, [(349000.0, 312000.0), (349100.0, 312050.0)])

    assert row is not None
    assert row["council"] == "Shropshire"
    assert row["source_id"] == "0000/1/1"
    assert row["prow_ref"] == "0000/1"
    assert row["designation"] == "public_footpath"
    assert row["licence"] == "OGL-3.0"
    assert row["attribution"] == "Contains OS data © Crown Copyright 2026"
    assert len(row["geometry_json"][0]) == 2


def test_normalise_skips_features_with_no_geometry() -> None:
    record = _record("0000/1/1", "0000/1", "Footpath")
    assert normalise(record, []) is None


def test_normalise_skips_unrecognised_route_status() -> None:
    record = _record("0000/1/1", "0000/1", "Permissive Path")
    assert normalise(record, [(349000.0, 312000.0)]) is None


def test_two_segments_sharing_a_path_code_get_distinct_source_ids() -> None:
    """Regression test for the same class of bug ingest_wiltshire.py's CHIP116 test
    guards against, using real Shropshire data as the example: PathCode "0000/1" in
    the actual shapefile covers two RouteCode segments — a Footpath ("0000/1/1") and
    a Bridleway ("0000/1/3"). Deduplicating on (council, prow_ref) alone would
    silently drop one; (council, source_id) must keep both.
    """
    footpath = _record("0000/1/1", "0000/1", "Footpath")
    bridleway = _record("0000/1/3", "0000/1", "Bridleway")

    footpath_row = normalise(footpath, [(349000.0, 312000.0), (349050.0, 312010.0)])
    bridleway_row = normalise(bridleway, [(349050.0, 312010.0), (349080.0, 312040.0)])

    assert footpath_row["prow_ref"] == bridleway_row["prow_ref"] == "0000/1"
    assert footpath_row["source_id"] != bridleway_row["source_id"]
    assert footpath_row["designation"] == "public_footpath"
    assert bridleway_row["designation"] == "public_bridleway"
