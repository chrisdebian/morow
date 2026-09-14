"""Tests for services/overpass_service.py's pure query-building logic.

No network access — fetch_prow_ways() itself isn't covered here, same
reasoning as auth_service.fetch_osm_user not having its own dedicated
test file (both are thin httpx wrappers, exercised indirectly via their
router's tests instead). _build_query() is a pure function worth testing
directly, same convention as every ingest_*.py script's own tests for
_bbox()/_prow_ref().
"""

from app.services.overpass_service import _build_query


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
