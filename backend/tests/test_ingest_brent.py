"""Tests for scripts/ingest_brent.py.

No network or database access. Every feature here is made up: no copy of Brent's real
data was available when the script was written (2027-01-01), only the field names.
"""

import asyncio
import json
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from scripts import ingest_brent
from scripts.ingest_brent import _extract_paths, _is_brent, normalise, normalise_all

# Made-up line near Wembley, in British National Grid.
LINE = {"type": "LineString", "coordinates": [[519000, 186000], [519100, 186050]]}


def _feature(feature_id: str | None = "prow.1", geometry=LINE, **properties) -> dict:
    return {
        "type": "Feature",
        "id": feature_id,
        "properties": {
            "authority": "Brent",
            "AccessType": "Footpath",
            "route_id": None,
            **properties,
        },
        "geometry": geometry,
    }


def test_normalise_maps_fields_and_leaves_path_number_empty() -> None:
    row = normalise(_feature())

    assert row is not None
    assert row["council"] == "Brent"
    assert row["source_id"] == "prow.1"
    assert row["prow_ref"] is None
    assert row["designation"] == "public_footpath"
    assert row["licence"] == "OGL-3.0"
    assert "Brent Council" in row["attribution"]
    assert "Natural England" in row["attribution"]


def test_normalise_reprojects_to_lon_lat_in_brent() -> None:
    row = normalise(_feature())

    assert row is not None
    assert len(row["geometry_json"]) == 1
    lon, lat = row["geometry_json"][0][0]
    assert lon == pytest.approx(-0.28, abs=0.01)
    assert lat == pytest.approx(51.56, abs=0.01)
    assert row["bbox_min_lon"] < row["bbox_max_lon"]
    assert row["bbox_min_lat"] < row["bbox_max_lat"]


def test_normalise_never_uses_route_id_as_a_path_number() -> None:
    row = normalise(_feature(route_id="1234"))
    assert row is not None
    assert row["prow_ref"] is None


@pytest.mark.parametrize(
    ("access_type", "designation"),
    [
        ("Footpath", "public_footpath"),
        (" PUBLIC FOOTPATH ", "public_footpath"),
        ("Bridleway", "public_bridleway"),
        ("Restricted Byway", "restricted_byway"),
        ("BOAT", "byway_open_to_all_traffic"),
    ],
)
def test_access_types(access_type: str, designation: str) -> None:
    row = normalise(_feature(AccessType=access_type))
    assert row is not None
    assert row["designation"] == designation


@pytest.mark.parametrize("access_type", [None, "", "Permissive Path"])
def test_normalise_skips_unrecognised_access_type(access_type: str | None) -> None:
    assert normalise(_feature(AccessType=access_type)) is None


def test_normalise_skips_missing_geometry() -> None:
    assert normalise(_feature(geometry=None)) is None
    assert (
        normalise(_feature(geometry={"type": "LineString", "coordinates": []})) is None
    )


def test_is_brent_matches_whole_word_only() -> None:
    assert _is_brent("Brent")
    assert _is_brent("Brent Rights of Way")
    assert _is_brent("LONDON BOROUGH OF BRENT")
    assert not _is_brent("Brentwood")
    assert not _is_brent(None)


def test_normalise_skips_other_authorities() -> None:
    assert normalise(_feature(authority="Enfield")) is None


@pytest.mark.parametrize(
    "point",
    [
        [-0.28, 51.56],  # degrees, not British National Grid
        [186000, 519000],  # easting and northing swapped
    ],
)
def test_normalise_refuses_wrong_coordinates(point: list[float]) -> None:
    geometry = {"type": "LineString", "coordinates": [point, point]}
    with pytest.raises(ValueError, match="EPSG:27700"):
        normalise(_feature(geometry=geometry))


def test_normalise_refuses_feature_without_id() -> None:
    with pytest.raises(ValueError, match="no id"):
        normalise(_feature(feature_id=None))


def test_extract_paths_keeps_separate_parts_and_drops_height() -> None:
    geometry = {
        "type": "MultiLineString",
        "coordinates": [
            [[1.0, 2.0, 50.0], [3.0, 4.0, 51.0]],
            [],
            [[5.0, 6.0], [7.0, 8.0]],
        ],
    }
    assert _extract_paths(geometry) == [
        [(1.0, 2.0), (3.0, 4.0)],
        [(5.0, 6.0), (7.0, 8.0)],
    ]


def test_extract_paths_ignores_other_geometry_types() -> None:
    assert _extract_paths({"type": "Point", "coordinates": [1.0, 2.0]}) == []


def test_normalise_all_refuses_repeated_ids() -> None:
    with pytest.raises(ValueError, match="Repeated feature ids: prow.1"):
        normalise_all([_feature(), _feature()])


def test_normalise_all_refuses_a_file_with_no_brent_paths() -> None:
    """Otherwise a wrong file would delete Brent's rows and put nothing back."""
    with pytest.raises(ValueError, match="No Brent"):
        normalise_all([_feature(authority="Enfield")])


def test_dry_run_reports_and_never_opens_the_database(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch, capsys: pytest.CaptureFixture[str]
) -> None:
    def fail(*args, **kwargs):
        raise AssertionError("a dry run must not open the database")

    monkeypatch.setattr(ingest_brent.asyncpg, "create_pool", fail)
    source = tmp_path / "brent.geojson"
    source.write_text(
        json.dumps(
            {
                "type": "FeatureCollection",
                "features": [
                    _feature("prow.1"),
                    _feature("prow.2", route_id="9"),
                    _feature("prow.3", AccessType="Permissive Path"),
                ],
            }
        )
    )

    asyncio.run(ingest_brent.ingest(source, write_to_db=False))

    output = capsys.readouterr().out
    assert "Normalised 2 ways (1 skipped)" in output
    assert "Permissive Path" in output
    assert "1 Brent features now have a route_id" in output
    assert "nothing written" in output


def test_missing_file_is_explained(tmp_path: Path) -> None:
    with pytest.raises(FileNotFoundError, match="Natural England"):
        asyncio.run(ingest_brent.ingest(tmp_path / "none.geojson", write_to_db=False))
