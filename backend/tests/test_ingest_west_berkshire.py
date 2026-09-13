"""Tests for scripts/ingest_west_berkshire.py's pure transformation logic.

No network, database, or filesystem access - normalise()/_bbox()/_prow_ref() operate on
plain dicts and coordinate tuples. (read_shapefile_zip()/ingest() aren't covered here, same
as every other council's ingest script - those need a real file/DB.)
"""

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.ingest_west_berkshire import (
    STATUS_TO_DESIGNATION,
    _bbox,
    _prow_ref,
    normalise,
)


def _record(route_code: str, status: str, parish: str = "ALDERMASTON") -> dict:
    return {
        "RouteCode": route_code,
        "StatusDesc": status,
        "ParishDesc": parish,
        "RouteNo": route_code.split("/")[1],
        "RouteLinkN": route_code.split("/")[2],
    }


def test_status_covers_all_four_west_berkshire_values() -> None:
    assert STATUS_TO_DESIGNATION["Footpath"] == "public_footpath"
    assert STATUS_TO_DESIGNATION["Bridleway"] == "public_bridleway"
    assert STATUS_TO_DESIGNATION["Restricted Byway"] == "restricted_byway"
    assert STATUS_TO_DESIGNATION["BOAT"] == "byway_open_to_all_traffic"


def test_bbox_across_multiple_points() -> None:
    points = [(-1.15, 51.38), (-1.16, 51.39), (-1.14, 51.37), (-1.17, 51.40)]
    min_lon, min_lat, max_lon, max_lat = _bbox(points)
    assert min_lon == -1.17
    assert min_lat == 51.37
    assert max_lon == -1.14
    assert max_lat == 51.40


def test_prow_ref_drops_the_route_link_segment_number() -> None:
    assert _prow_ref("ALDE/1/1") == "ALDE/1"
    assert _prow_ref("ALDE/12/2") == "ALDE/12"


def test_normalise_reprojects_bng_to_wgs84() -> None:
    # A real West Berkshire shapefile point (459459.21692921687, 165531.7962968722),
    # near Aldermaston - expected WGS84 value computed directly via pyproj, not
    # guessed, so this proves the actual transform, not just "some numbers came out".
    record = _record("ALDE/1/1", "Footpath")

    row = normalise(record, [(459459.21692921687, 165531.7962968722)])

    assert row is not None
    lon, lat = row["geometry_json"][0][0]
    assert lon == pytest.approx(-1.146937, abs=1e-5)
    assert lat == pytest.approx(51.385726, abs=1e-5)


def test_normalise_maps_fields_correctly() -> None:
    record = _record("ALDE/1/1", "Footpath")

    row = normalise(
        record,
        [
            (459459.21692921687, 165531.7962968722),
            (459442.5371514298, 165527.25753704272),
        ],
    )

    assert row is not None
    assert row["council"] == "West Berkshire"
    assert row["source_id"] == "ALDE/1/1"
    assert row["prow_ref"] == "ALDE/1"
    assert row["designation"] == "public_footpath"
    assert row["licence"] == "OGL-3.0"
    assert "Open Government Licence" in row["attribution"]
    assert len(row["geometry_json"][0]) == 2


def test_normalise_skips_features_with_no_geometry() -> None:
    record = _record("ALDE/1/1", "Footpath")
    assert normalise(record, []) is None


def test_normalise_skips_unrecognised_status() -> None:
    record = _record("ALDE/1/1", "Permissive Path")
    assert normalise(record, [(459459.21692921687, 165531.7962968722)]) is None


def test_two_segments_sharing_a_prow_ref_get_distinct_source_ids() -> None:
    """Regression test for the same class of bug every other council's ingest script
    guards against, using real West Berkshire data as the example: RouteCode
    "ALDE/1/1"-"ALDE/1/4" in the actual shapefile are four distinct segments of one
    path. Deduplicating on (council, prow_ref) alone would silently drop three of
    them; (council, source_id) must keep all four.
    """
    footpath = _record("ALDE/1/1", "Footpath")
    bridleway = _record("ALDE/1/2", "Bridleway")

    footpath_row = normalise(
        footpath,
        [
            (459459.21692921687, 165531.7962968722),
            (459442.5371514298, 165527.25753704272),
        ],
    )
    bridleway_row = normalise(
        bridleway,
        [
            (459442.5371514298, 165527.25753704272),
            (459404.9232037347, 165517.58033295907),
        ],
    )

    assert footpath_row["prow_ref"] == bridleway_row["prow_ref"] == "ALDE/1"
    assert footpath_row["source_id"] != bridleway_row["source_id"]
    assert footpath_row["designation"] == "public_footpath"
    assert bridleway_row["designation"] == "public_bridleway"
