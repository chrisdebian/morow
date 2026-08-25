"""Ingest North Somerset Council's Rights of Way shapefile into the council_ways table.

Third council after Wiltshire and Shropshire (see ingest_wiltshire.py,
ingest_shropshire.py). Same shape as Shropshire, not Wiltshire: no live API yet,
just a static shapefile emailed directly. Aaron Jones (GIS Manager) confirmed
2026-07-27 the council is looking at WFS/API publication options alongside
National Data Library publication, but gave no timeline - re-check periodically
rather than assuming this stays the only source. See
prow-open-data/source-data/north-somerset/PROVENANCE.md for full provenance.

Source file: prow-open-data/source-data/north-somerset/PROW.zip (not committed -
gitignored per that repo's source-data/README.md; download from Aaron's email if
missing).

Licence: Open Government Licence v3, confirmed directly by Aaron Jones. Required
attribution per his reply includes both a short Crown Copyright line and a longer
accuracy/currency caveat - the caveat is recorded in full in PROVENANCE.md rather
than duplicated into every row here, matching how Shropshire's caveat is handled.

Run manually for now: python -m scripts.ingest_north_somerset
"""

import asyncio
import json
import sys
from pathlib import Path
from zipfile import ZipFile

import asyncpg
import shapefile
from pyproj import Transformer

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from app.config import get_settings  # noqa: E402

# Sibling-repo layout on this machine: ~/dev/MOROW/ next to ~/dev/prow-open-data/.
SHAPEFILE_ZIP = (
    Path(__file__).resolve().parent.parent.parent.parent
    / "prow-open-data"
    / "source-data"
    / "north-somerset"
    / "PROW.zip"
)
COUNCIL_NAME = "North Somerset"
LICENCE = "OGL-3.0"
ATTRIBUTION = (
    "The authority's data contains Ordnance Survey data (c) Crown copyright "
    "and database rights 2026 OS AC0000850571"
)

# North Somerset's shapefile is in British National Grid (EPSG:27700), same as
# Shropshire's - no server-side reprojection available, so it's done locally.
_TO_WGS84 = Transformer.from_crs("EPSG:27700", "EPSG:4326", always_xy=True)

# Status -> MOROW designation, confirmed 2026-07-27 against the actual shapefile:
# 3,232 records, exactly these 4 distinct values, none missing or unrecognised
# (2706 Footpath, 366 Bridleway, 158 Restricted Byway, 2 BOAT) - same four
# categories and field shape as Shropshire's RouteStatu, different field name.
STATUS_TO_DESIGNATION = {
    "Footpath": "public_footpath",
    "Bridleway": "public_bridleway",
    "Restricted Byway": "restricted_byway",
    "BOAT": "byway_open_to_all_traffic",
}


def _bbox(points: list[tuple[float, float]]) -> tuple[float, float, float, float]:
    lons = [p[0] for p in points]
    lats = [p[1] for p in points]
    return min(lons), min(lats), max(lons), max(lats)


def normalise(record: dict, points_bng: list[tuple[float, float]]) -> dict | None:
    """Pure transform: one shapefile (attributes, points) pair -> one council_ways row.

    points_bng are raw British National Grid (easting, northing) points, as read
    straight off the shapefile - reprojection to WGS84 happens in here, not in the
    caller, so this stays a single testable unit like Shropshire's normalise().
    """
    designation = STATUS_TO_DESIGNATION.get(record.get("Status"))
    if designation is None or not points_bng:
        return None

    points_wgs84 = [
        _TO_WGS84.transform(easting, northing) for easting, northing in points_bng
    ]
    min_lon, min_lat, max_lon, max_lat = _bbox(points_wgs84)

    return {
        "council": COUNCIL_NAME,
        # RouteCode is unique per segment (verified 2026-07-27: 3232/3232 unique
        # across the full file, and identical to KeyID in every record) - same
        # one-off-static-file caveat as Shropshire's RouteCode: no guarantee a
        # future re-export keeps these values stable across ingestion runs.
        "source_id": record["RouteCode"],
        # PROW_Ref groups segments belonging to one PRoW reference - the same
        # multi-segment pattern as Shropshire's PathCode/Wiltshire's CHIP116
        # (see test_two_segments_sharing_a_prow_ref_get_distinct_source_ids
        # below). Confirmed for real: 847 distinct PROW_Ref values across 3232
        # RouteCodes, 415 of them shared by more than one segment.
        "prow_ref": record.get("PROW_Ref"),
        "designation": designation,
        # Wrapped in an outer list to match Wiltshire's geometry_json convention
        # (a list of paths, even when there's only one) — ArcGIS's own "paths"
        # shape is genuinely multi-path, and every consumer (osm_gap_finder.py,
        # cluster_by_settlement.py) is written against that shape.
        "geometry_json": [points_wgs84],
        "bbox_min_lon": min_lon,
        "bbox_min_lat": min_lat,
        "bbox_max_lon": max_lon,
        "bbox_max_lat": max_lat,
        "licence": LICENCE,
        "attribution": ATTRIBUTION,
    }


def read_shapefile_zip(zip_path: Path) -> list[tuple[dict, list[tuple[float, float]]]]:
    """Reads every feature straight out of the zipped shapefile, no extraction to disk."""
    with ZipFile(zip_path) as archive:
        with (
            archive.open("PROW.shp") as shp,
            archive.open("PROW.shx") as shx,
            archive.open("PROW.dbf") as dbf,
        ):
            reader = shapefile.Reader(shp=shp, shx=shx, dbf=dbf)
            return [
                (record.as_dict(), shape.points)
                for shape, record in zip(reader.shapes(), reader.records())
            ]


async def ingest() -> None:
    if not SHAPEFILE_ZIP.exists():
        raise FileNotFoundError(
            f"{SHAPEFILE_ZIP} not found. Download PROW.zip from Aaron Jones's "
            "email and place it there - see prow-open-data/source-data/README.md."
        )

    print(f"Reading {SHAPEFILE_ZIP}...")
    raw_features = read_shapefile_zip(SHAPEFILE_ZIP)
    print(f"Read {len(raw_features)} raw features")

    rows = [
        r
        for record, points in raw_features
        if (r := normalise(record, points)) is not None
    ]
    skipped = len(raw_features) - len(rows)
    print(
        f"Normalised {len(rows)} ways ({skipped} skipped - no geometry or unrecognised Status)"
    )

    settings = get_settings()
    pool = await asyncpg.create_pool(settings.database_url)

    async with pool.acquire() as conn:
        async with conn.transaction():
            await conn.execute(
                "DELETE FROM council_ways WHERE council = $1", COUNCIL_NAME
            )
            for row in rows:
                await conn.execute(
                    """
                    INSERT INTO council_ways
                        (council, source_id, prow_ref, designation, geometry_json,
                         bbox_min_lon, bbox_min_lat, bbox_max_lon, bbox_max_lat,
                         licence, attribution)
                    VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
                    ON CONFLICT (council, source_id) DO UPDATE SET
                        prow_ref = EXCLUDED.prow_ref,
                        designation = EXCLUDED.designation,
                        geometry_json = EXCLUDED.geometry_json,
                        bbox_min_lon = EXCLUDED.bbox_min_lon,
                        bbox_min_lat = EXCLUDED.bbox_min_lat,
                        bbox_max_lon = EXCLUDED.bbox_max_lon,
                        bbox_max_lat = EXCLUDED.bbox_max_lat,
                        licence = EXCLUDED.licence,
                        ingested_at = now()
                    """,
                    row["council"],
                    row["source_id"],
                    row["prow_ref"],
                    row["designation"],
                    json.dumps(row["geometry_json"]),
                    row["bbox_min_lon"],
                    row["bbox_min_lat"],
                    row["bbox_max_lon"],
                    row["bbox_max_lat"],
                    row["licence"],
                    row["attribution"],
                )

    print(f"Ingested {len(rows)} North Somerset council ways.")
    await pool.close()


if __name__ == "__main__":
    asyncio.run(ingest())
