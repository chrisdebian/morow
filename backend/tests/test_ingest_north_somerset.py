"""Tests for scripts/ingest_north_somerset.py's pure transformation logic.

No network, database, or filesystem access - normalise()/_bbox() operate on plain
dicts and coordinate tuples. (read_shapefile_zip()/ingest() aren't covered here, same
as ingest_shropshire.py's/ingest_wiltshire.py's equivalents - those need a real
file/DB.)
"""

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.ingest_north_somerset import STATUS_TO_DESIGNATION, _bbox, normalise


def _record(route_code: str, prow_ref: str, status: str) -> dict:
    return {
        "RouteCode": route_code,
        "Status": status,
        "KeyID": route_code,  # always identical to RouteCode in the real data
        "PROW_Ref": prow_ref,
        "MI_STYLE": "",
        "MI_PRINX": 1,
    }


def test_status_covers_all_four_north_somerset_values() -> None:
    assert STATUS_TO_DESIGNATION["Footpath"] == "public_footpath"
    assert STATUS_TO_DESIGNATION["Bridleway"] == "public_bridleway"
    assert STATUS_TO_DESIGNATION["Restricted Byway"] == "restricted_byway"
    assert STATUS_TO_DESIGNATION["BOAT"] == "byway_open_to_all_traffic"


def test_bbox_across_multiple_points() -> None:
    points = [(-2.73, 51.33), (-2.74, 51.34), (-2.72, 51.32), (-2.75, 51.35)]
    min_lon, min_lat, max_lon, max_lat = _bbox(points)
    assert min_lon == -2.75
    assert min_lat == 51.32
    assert max_lon == -2.72
    assert max_lat == 51.35


def test_normalise_reprojects_bng_to_wgs84() -> None:
    # A real North Somerset shapefile point (348663.41, 159269.87, near Clevedon) -
    # expected WGS84 value computed directly via pyproj, not guessed, so this proves
    # the actual transform, not just "some numbers came out".
    record = _record("AX10/1/10", "1/10", "Bridleway")

    row = normalise(record, [(348663.41, 159269.87)])

    assert row is not None
    lon, lat = row["geometry_json"][0][0]
    assert lon == pytest.approx(-2.738218, abs=1e-5)
    assert lat == pytest.approx(51.330195, abs=1e-5)


def test_normalise_maps_fields_correctly() -> None:
    record = _record("AX10/1/10", "1/10", "Bridleway")

    row = normalise(record, [(348663.41, 159269.87), (348700.0, 159300.0)])

    assert row is not None
    assert row["council"] == "North Somerset"
    assert row["source_id"] == "AX10/1/10"
    assert row["prow_ref"] == "1/10"
    assert row["designation"] == "public_bridleway"
    assert row["licence"] == "OGL-3.0"
    assert "Crown copyright" in row["attribution"]
    assert len(row["geometry_json"][0]) == 2


def test_normalise_skips_features_with_no_geometry() -> None:
    record = _record("AX10/1/10", "1/10", "Bridleway")
    assert normalise(record, []) is None


def test_normalise_skips_unrecognised_status() -> None:
    record = _record("AX10/1/10", "1/10", "Permissive Path")
    assert normalise(record, [(348663.41, 159269.87)]) is None


def test_two_segments_sharing_a_prow_ref_get_distinct_source_ids() -> None:
    """Regression test for the same class of bug ingest_wiltshire.py's CHIP116 test
    and ingest_shropshire.py's PathCode test guard against, using real North Somerset
    data as the example: PROW_Ref "1/10" in the actual shapefile covers multiple
    RouteCode segments. Deduplicating on (council, prow_ref) alone would silently
    drop some; (council, source_id) must keep all of them.
    """
    footpath = _record("AX10/1/10", "1/10", "Footpath")
    bridleway = _record("AX10/2/10", "1/10", "Bridleway")

    footpath_row = normalise(footpath, [(348663.41, 159269.87), (348700.0, 159300.0)])
    bridleway_row = normalise(bridleway, [(348700.0, 159300.0), (348750.0, 159350.0)])

    assert footpath_row["prow_ref"] == bridleway_row["prow_ref"] == "1/10"
    assert footpath_row["source_id"] != bridleway_row["source_id"]
    assert footpath_row["designation"] == "public_footpath"
    assert bridleway_row["designation"] == "public_bridleway"
