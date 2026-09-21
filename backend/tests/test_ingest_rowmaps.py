"""Tests for scripts/ingest_rowmaps.py's pure transformation logic.

No network or database access - normalise()/_prow_ref()/extract_attribution()
operate on plain dicts, same as every other ingest_*.py test file (fetch_file()/
ingest() aren't covered here, same reasoning as ingest_shropshire.py's own tests).
"""

import sys
from datetime import date, datetime, timezone
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts.ingest_rowmaps import (
    DESIGNATION_BY_FILE_INDEX,
    _bbox,
    _prow_ref,
    date_to_utc_midnight,
    extract_attribution,
    normalise,
    parse_source_updated_at,
)


def _feature(name: str, description: str, coordinates: list[list[float]]) -> dict:
    return {
        "type": "Feature",
        "properties": {"Name": name, "Description": description, "Attribution": ""},
        "geometry": {"type": "LineString", "coordinates": coordinates},
    }


def test_designation_by_file_index_covers_all_four_types() -> None:
    assert DESIGNATION_BY_FILE_INDEX[1] == ("public_footpath", "Fo")
    assert DESIGNATION_BY_FILE_INDEX[2] == ("public_bridleway", "Br")
    assert DESIGNATION_BY_FILE_INDEX[3] == ("restricted_byway", "Re")
    assert DESIGNATION_BY_FILE_INDEX[4] == ("byway_open_to_all_traffic", "BO")


def test_bbox_across_multiple_points() -> None:
    points = [(-2.10, 51.46), (-2.11, 51.47), (-2.09, 51.45), (-2.12, 51.48)]
    min_lon, min_lat, max_lon, max_lat = _bbox(points)
    assert min_lon == -2.12
    assert min_lat == 51.45
    assert max_lon == -2.09
    assert max_lat == 51.48


def test_prow_ref_numeric_path_group() -> None:
    # Real Shropshire example: "SH|0000|1/1" -> "0000/1", matching
    # ingest_shropshire.py's own PathCode convention exactly.
    assert _prow_ref("SH|0000|1/1") == "0000/1"


def test_prow_ref_alpha_path_group() -> None:
    # Real West Berkshire example - confirms the middle field isn't always numeric
    # (found 2026-09-14 comparing two real authorities before writing this parser).
    assert _prow_ref("WB|ALDE|1/3") == "ALDE/1"


def test_prow_ref_returns_none_for_malformed_name() -> None:
    assert _prow_ref("not-pipe-delimited") is None


def test_normalise_maps_fields_correctly() -> None:
    feature = _feature(
        "SH|0000|1/1",
        "Fo|SH:1|0.026|44|-2.51375|52.97150|-2.51360|52.97187|365595,341695|365605,341736",
        [[-2.51375, 52.97150], [-2.51360, 52.97187]],
    )

    row = normalise(feature, "Shropshire", "public_footpath", "Fo")

    assert row is not None
    assert row["council"] == "Shropshire"
    assert row["source_id"] == "SH:1"
    assert row["prow_ref"] == "0000/1"
    assert row["designation"] == "public_footpath"
    assert row["licence"] == "OGL-3.0"
    assert row["geometry_json"] == [[(-2.51375, 52.9715), (-2.5136, 52.97187)]]


def test_normalise_skips_when_type_code_does_not_match_expected_file() -> None:
    # Description says "Br" (bridleway) but this feature came from the footpaths
    # file (expected_designation/expected_type_code = footpath) - a real safety
    # net, not a hypothetical: catches a future authority whose file order differs
    # from the two already confirmed (Shropshire, West Berkshire).
    feature = _feature(
        "SH|0000|1/1",
        "Br|SH:1|0.026|44|-2.51375|52.97150|-2.51360|52.97187|365595,341695|365605,341736",
        [[-2.51375, 52.97150], [-2.51360, 52.97187]],
    )

    assert normalise(feature, "Shropshire", "public_footpath", "Fo") is None


def test_normalise_skips_single_point_degenerate_linestring() -> None:
    # Regression test for a real feature found 2026-09-14 checking Swindon:
    # "SD:4" is a genuine zero-length LineString, start == end coordinate,
    # length "0" in Description. Can't be rendered as a path.
    feature = _feature(
        "SD|Bishopstone and Hinton Parva|BH1",
        "Fo|SD:4|0|none|-1.66386|51.54847|-1.66386|51.54847|423404,183340|423404,183340",
        [[-1.66386, 51.54847]],
    )
    assert normalise(feature, "Swindon", "public_footpath", "Fo") is None


def test_normalise_skips_features_with_no_geometry() -> None:
    feature = _feature(
        "SH|0000|1/1",
        "Fo|SH:1|0.026|44|-2.51375|52.97150|-2.51360|52.97187|365595,341695|365605,341736",
        [],
    )
    assert normalise(feature, "Shropshire", "public_footpath", "Fo") is None


def test_normalise_skips_non_linestring_geometry() -> None:
    feature = _feature(
        "SH|0000|1/1",
        "Fo|SH:1|0.026|44|-2.51375|52.97150|-2.51360|52.97187|365595,341695|365605,341736",
        [[-2.51375, 52.97150]],
    )
    feature["geometry"]["type"] = "Point"
    assert normalise(feature, "Shropshire", "public_footpath", "Fo") is None


def test_two_segments_sharing_a_path_group_get_distinct_source_ids() -> None:
    """Regression test for the same class of bug ingest_wiltshire.py's/
    ingest_shropshire.py's own CHIP116/0000-1 tests guard against: two segments of
    one path, sharing a prow_ref, must keep distinct source_ids so neither gets
    silently dropped on (council, source_id) conflict.
    """
    footpath = _feature(
        "SH|0000|1/1",
        "Fo|SH:1|0.026|44|-2.51375|52.97150|-2.51360|52.97187|365595,341695|365605,341736",
        [[-2.51375, 52.97150], [-2.51360, 52.97187]],
    )
    bridleway = _feature(
        "SH|0000|1/3",
        "Br|SH:2|0.075|114|-2.51360|52.97187|-2.51340|52.97210|365605,341736|365630,341760",
        [[-2.51360, 52.97187], [-2.51340, 52.97210]],
    )

    footpath_row = normalise(footpath, "Shropshire", "public_footpath", "Fo")
    bridleway_row = normalise(bridleway, "Shropshire", "public_bridleway", "Br")

    assert footpath_row["prow_ref"] == bridleway_row["prow_ref"] == "0000/1"
    assert footpath_row["source_id"] != bridleway_row["source_id"]
    assert footpath_row["designation"] == "public_footpath"
    assert bridleway_row["designation"] == "public_bridleway"


def test_extract_attribution_finds_the_one_non_empty_string() -> None:
    features = [
        _feature("SH|0000|1/1", "Fo|SH:1|0.026|44|1|2|3|4|5|6", [[1, 2], [3, 4]]),
        _feature("SH|0000|1/2", "Fo|SH:2|0.026|44|1|2|3|4|5|6", [[1, 2], [3, 4]]),
    ]
    features[1]["properties"]["Attribution"] = "The real attribution text"

    assert extract_attribution(features) == "The real attribution text"


def test_extract_attribution_returns_none_when_all_blank() -> None:
    features = [
        _feature("SH|0000|1/1", "Fo|SH:1|0.026|44|1|2|3|4|5|6", [[1, 2], [3, 4]])
    ]
    assert extract_attribution(features) is None


def test_parse_source_updated_at_ordinal_day_month_year() -> None:
    # Real examples seen across 2026-09-21's Rowmaps batches, ordinal suffix varies.
    assert parse_source_updated_at(
        "... The date of this data is 21st July 2025."
    ) == date(2025, 7, 21)
    assert parse_source_updated_at(
        "... The date of this data is 8th March 2013."
    ) == date(2013, 3, 8)
    assert parse_source_updated_at(
        "... The date of this data is 1st August 2025."
    ) == date(2025, 8, 1)
    assert parse_source_updated_at(
        "... The date of this data is 2nd May 2025."
    ) == date(2025, 5, 2)
    assert parse_source_updated_at(
        "... The date of this data is 3rd September 2026."
    ) == date(2026, 9, 3)


def test_parse_source_updated_at_quarter_only_approximates_to_quarter_start() -> None:
    # Trafford's real attribution text only gives "Q1 2015" - no day precision
    # exists to extract, so this is deliberately an approximation, not a guess
    # at a day that was never provided.
    assert parse_source_updated_at("... The date of this data is Q1 2015.") == date(
        2015, 1, 1
    )
    assert parse_source_updated_at("... The date of this data is Q3 2020.") == date(
        2020, 7, 1
    )


def test_parse_source_updated_at_returns_none_for_unrecognised_format() -> None:
    assert parse_source_updated_at("No date sentence at all here.") is None


def test_parse_source_updated_at_returns_none_for_invalid_calendar_date() -> None:
    # 31st is a real ordinal Rowmaps could use, but not every month has one -
    # a malformed/unexpected source string shouldn't crash the ingest.
    assert (
        parse_source_updated_at("The date of this data is 31st February 2025.") is None
    )


def test_date_to_utc_midnight_is_explicit_utc_regardless_of_local_timezone() -> None:
    # Regression test: a naive date passed straight to asyncpg's timestamptz
    # column was found to shift by a day on a BST (UTC+1) machine - asyncpg
    # treated it as local midnight, storing 23:00 UTC the previous day. This
    # must always produce midnight UTC on the correct day, not something that
    # depends on the machine it happens to run on.
    result = date_to_utc_midnight(date(2015, 1, 1))
    assert result == datetime(2015, 1, 1, 0, 0, tzinfo=timezone.utc)
    assert result.tzinfo is timezone.utc
