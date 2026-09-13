"""Tests for scripts/ingest_enfield.py's pure transformation logic.

No network, database, GDAL, or filesystem access - normalise()/_bbox()/_extract_paths()/
dedupe_source_ids() all operate on plain dicts, coordinate tuples, and already-parsed
GeoJSON-shaped geometry dicts. (read_tab_layer()/ingest() aren't covered here, same as
every other council's ingest script - those need a real file/GDAL/DB.)
"""

import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.ingest_enfield import (
    LAYER_CONFIG,
    _bbox,
    _extract_paths,
    dedupe_source_ids,
    normalise,
)


def test_layer_config_covers_all_three_layers() -> None:
    assert LAYER_CONFIG["footpaths_2001_tt"]["designation"] == "public_footpath"
    assert LAYER_CONFIG["bridleways_2001_tt"]["designation"] == "public_bridleway"
    assert LAYER_CONFIG["boats_2001_tt"]["designation"] == "byway_open_to_all_traffic"


def test_bbox_across_multiple_points() -> None:
    points = [(-0.11, 51.68), (-0.12, 51.69), (-0.10, 51.67), (-0.13, 51.70)]
    min_lon, min_lat, max_lon, max_lat = _bbox(points)
    assert min_lon == -0.13
    assert min_lat == 51.67
    assert max_lon == -0.10
    assert max_lat == 51.70


def test_extract_paths_from_linestring() -> None:
    geometry = {"type": "LineString", "coordinates": [[1.0, 2.0], [3.0, 4.0]]}
    assert _extract_paths(geometry) == [[(1.0, 2.0), (3.0, 4.0)]]


def test_extract_paths_from_multilinestring() -> None:
    # Real shape from the data: 4 of 338 footpath features are MultiLineString (one
    # path made of disconnected segments) - confirmed 2026-09-13.
    geometry = {
        "type": "MultiLineString",
        "coordinates": [
            [[1.0, 2.0], [3.0, 4.0]],
            [[5.0, 6.0], [7.0, 8.0], [9.0, 10.0]],
        ],
    }
    assert _extract_paths(geometry) == [
        [(1.0, 2.0), (3.0, 4.0)],
        [(5.0, 6.0), (7.0, 8.0), (9.0, 10.0)],
    ]


def test_extract_paths_ignores_unrecognised_geometry_type() -> None:
    assert _extract_paths({"type": "Point", "coordinates": [1.0, 2.0]}) == []


def test_normalise_reprojects_bng_to_wgs84() -> None:
    # A real Enfield footpath point (530804.48, 200050.74) - expected WGS84 value
    # computed directly via pyproj, not guessed, so this proves the actual transform.
    record = {"Number": 3, "KEYVAL": "FOOTPA1", "code": "ALL"}

    row = normalise("footpaths_2001_tt", record, [[(530804.48, 200050.74)]])

    assert row is not None
    lon, lat = row["geometry_json"][0][0]
    assert lon == pytest.approx(-0.109302, abs=1e-5)
    assert lat == pytest.approx(51.683990, abs=1e-5)


def test_normalise_maps_fields_correctly_for_footpath() -> None:
    record = {"Number": 3, "KEYVAL": "FOOTPA1", "code": "ALL"}

    row = normalise(
        "footpaths_2001_tt", record, [[(530804.48, 200050.74), (530797.98, 200036.24)]]
    )

    assert row is not None
    assert row["council"] == "Enfield"
    assert row["source_id"] == "footpaths_2001_tt:FOOTPA1"
    assert row["prow_ref"] == "FP3"
    assert row["designation"] == "public_footpath"
    assert row["licence"] == "OGL-3.0"
    assert row["attribution"] == "London Borough of Enfield"
    assert len(row["geometry_json"][0]) == 2


def test_normalise_maps_fields_correctly_for_bridleway_uppercase_fields() -> None:
    # Bridleways/boats use NUMBER (uppercase), not Number - a real, confirmed
    # difference between the layers' schemas, not a typo.
    record = {"NUMBER": 330, "KEYVAL": "BRIDLE7", "CODE": ""}

    row = normalise("bridleways_2001_tt", record, [[(530804.48, 200050.74)]])

    assert row is not None
    assert row["source_id"] == "bridleways_2001_tt:BRIDLE7"
    assert row["prow_ref"] == "BR330"
    assert row["designation"] == "public_bridleway"


def test_normalise_falls_back_to_number_when_keyval_blank() -> None:
    # A real gap in the source data: 10 of 338 footpath records have KEYVAL == "" -
    # confirmed 2026-09-13, not a parsing bug.
    record = {"Number": 341, "KEYVAL": "", "code": ""}

    row = normalise("footpaths_2001_tt", record, [[(530804.48, 200050.74)]])

    assert row is not None
    assert row["source_id"] == "footpaths_2001_tt:number-341"


def test_normalise_skips_features_with_no_geometry() -> None:
    record = {"Number": 3, "KEYVAL": "FOOTPA1", "code": "ALL"}
    assert normalise("footpaths_2001_tt", record, []) is None
    assert normalise("footpaths_2001_tt", record, [[]]) is None


def test_normalise_skips_unrecognised_layer() -> None:
    record = {"Number": 3, "KEYVAL": "FOOTPA1", "code": "ALL"}
    assert normalise("not_a_real_layer", record, [[(530804.48, 200050.74)]]) is None


def test_dedupe_source_ids_leaves_unique_ids_unchanged() -> None:
    rows = [{"source_id": "a"}, {"source_id": "b"}]
    assert dedupe_source_ids(rows) == rows


def test_dedupe_source_ids_suffixes_repeats() -> None:
    """Regression test for the real BRIDLE7 case: two genuinely different bridleway
    segments (different LOCATION text, different geometry, same NUMBER 330) share the
    same KEYVAL. Both must survive ingestion under distinct source_ids, not collide
    or silently overwrite each other via the (council, source_id) upsert key.
    """
    rows = [
        {"source_id": "bridleways_2001_tt:BRIDLE7", "prow_ref": "BR330"},
        {"source_id": "bridleways_2001_tt:BRIDLE7", "prow_ref": "BR330"},
        {"source_id": "footpaths_2001_tt:FOOTPA1", "prow_ref": "FP3"},
    ]

    deduped = dedupe_source_ids(rows)

    ids = [r["source_id"] for r in deduped]
    assert len(ids) == len(set(ids))
    assert ids[0] == "bridleways_2001_tt:BRIDLE7"
    assert ids[1] == "bridleways_2001_tt:BRIDLE7-2"
    assert ids[2] == "footpaths_2001_tt:FOOTPA1"
    # prow_ref (a real grouping key, unlike source_id) must be untouched by dedup.
    assert deduped[0]["prow_ref"] == deduped[1]["prow_ref"] == "BR330"
