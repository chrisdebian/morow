"""Tests for scripts/ingest_wiltshire.py's pure transformation logic.

No network or database access — normalise()/_bbox() operate on plain dicts.
"""

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.ingest_wiltshire import TYPE_TO_DESIGNATION, _bbox, normalise


def _feature(object_id: int, ref: str, type_code: str, paths: list) -> dict:
    return {
        "attributes": {
            "OBJECTID": object_id,
            "REF": ref,
            "TYPE": type_code,
            "PATHNO": ref,
            "LENGTH": 100,
            "LYR_NAME": "Footpath",
        },
        "geometry": {"paths": paths},
    }


def test_type_to_designation_covers_all_four_wiltshire_codes() -> None:
    assert TYPE_TO_DESIGNATION["1"] == "byway_open_to_all_traffic"
    assert TYPE_TO_DESIGNATION["2"] == "restricted_byway"
    assert TYPE_TO_DESIGNATION["3"] == "public_bridleway"
    assert TYPE_TO_DESIGNATION["4"] == "public_footpath"


def test_bbox_across_multiple_paths() -> None:
    paths = [
        [[-2.10, 51.46], [-2.11, 51.47]],
        [[-2.09, 51.45], [-2.12, 51.48]],
    ]
    min_lon, min_lat, max_lon, max_lat = _bbox(paths)
    assert min_lon == -2.12
    assert min_lat == 51.45
    assert max_lon == -2.09
    assert max_lat == 51.48


def test_normalise_maps_fields_correctly() -> None:
    feature = _feature(1218935, "CHIP116", "4", [[[-2.10, 51.46], [-2.11, 51.47]]])

    row = normalise(feature)

    assert row is not None
    assert row["council"] == "Wiltshire"
    assert row["source_id"] == "1218935"
    assert row["prow_ref"] == "CHIP116"
    assert row["designation"] == "public_footpath"
    assert row["geometry_json"] == [[[-2.10, 51.46], [-2.11, 51.47]]]
    assert row["licence"] == "OGL-3.0"


def test_normalise_skips_features_with_no_geometry() -> None:
    feature = {"attributes": {"OBJECTID": 1, "REF": "X", "TYPE": "4"}}
    assert normalise(feature) is None


def test_normalise_skips_unrecognised_type_codes() -> None:
    feature = _feature(1, "X", "9", [[[-2.0, 51.0], [-2.01, 51.01]]])
    assert normalise(feature) is None


def test_two_segments_sharing_a_prow_ref_get_distinct_source_ids() -> None:
    """Regression test for a real data-loss bug found 2026-07-12: Wiltshire's
    CHIP116 has both a footpath and a bridleway segment sharing one REF.
    Deduplicating on (council, prow_ref) alone silently dropped one of them;
    (council, source_id) must keep both.
    """
    footpath = _feature(1218935, "CHIP116", "4", [[[-2.10, 51.46], [-2.11, 51.47]]])
    bridleway = _feature(1234334, "CHIP116", "3", [[[-2.10, 51.46], [-2.105, 51.463]]])

    footpath_row = normalise(footpath)
    bridleway_row = normalise(bridleway)

    assert footpath_row["prow_ref"] == bridleway_row["prow_ref"] == "CHIP116"
    assert footpath_row["source_id"] != bridleway_row["source_id"]
    assert footpath_row["designation"] == "public_footpath"
    assert bridleway_row["designation"] == "public_bridleway"
