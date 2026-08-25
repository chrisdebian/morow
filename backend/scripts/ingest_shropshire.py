"""Ingest Shropshire Council's Rights of Way shapefile into the council_ways table.

Second council after Wiltshire (see ingest_wiltshire.py), and a genuinely different
ingestion shape, not a copy with the URL swapped: Shropshire has no live API yet.
Julie Edwards (GIS Specialist) confirmed 2026-07-14 they have the software to build a
WMS, but that's on their "to do" list with no timeline, and a WMS wouldn't help anyway
— it only serves rendered map images, not queryable geometry. Flagged the WMS-vs-WFS
distinction back to her the same day, before any council development effort was spent.
Until/unless a real feature service exists, this reads the static shapefile she emailed
directly. See prow-open-data/source-data/shropshire/PROVENANCE.md for full provenance.

Source file: prow-open-data/source-data/shropshire/RightsOfWay.zip (not committed —
gitignored per that repo's source-data/README.md; download from Julie's email if missing).

Licence: Open Government Licence (OGL), via a derived data exemption (Julie's own
wording). Required attribution per her reply: "Contains OS data © Crown Copyright 2026".

Run manually for now: python -m scripts.ingest_shropshire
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
    / "shropshire"
    / "RightsOfWay.zip"
)
COUNCIL_NAME = "Shropshire"
LICENCE = "OGL-3.0"
ATTRIBUTION = "Contains OS data © Crown Copyright 2026"

# Shropshire's shapefile is in British National Grid (EPSG:27700). Wiltshire's
# ArcGIS FeatureServer reprojects to WGS84 server-side (outSR=4326 in
# ingest_wiltshire.py); there's no server here to do that, so it's done locally.
_TO_WGS84 = Transformer.from_crs("EPSG:27700", "EPSG:4326", always_xy=True)

# RouteStatu (DBF-truncated "RouteStatus") -> MOROW designation, confirmed 2026-07-14
# against the actual shapefile: 14,053 records, exactly these 4 distinct values, none
# missing or unrecognised.
ROUTE_STATUS_TO_DESIGNATION = {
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
    straight off the shapefile — reprojection to WGS84 happens in here, not in the
    caller, so this stays a single testable unit like Wiltshire's normalise().
    """
    designation = ROUTE_STATUS_TO_DESIGNATION.get(record.get("RouteStatu"))
    if designation is None or not points_bng:
        return None

    points_wgs84 = [
        _TO_WGS84.transform(easting, northing) for easting, northing in points_bng
    ]
    min_lon, min_lat, max_lon, max_lat = _bbox(points_wgs84)

    return {
        "council": COUNCIL_NAME,
        # RouteCode is unique per segment (verified 2026-07-14: 14053/14053 unique
        # across the full file) — unlike Wiltshire's ArcGIS OBJECTID, there's no
        # guarantee a future re-export keeps the same RouteCode values stable across
        # ingestion runs, since this is a one-off static file, not a live queried
        # source. Acceptable for now; revisit if/when a real feature service exists.
        "source_id": record["RouteCode"],
        # PathCode groups segments belonging to one PRoW reference — the same
        # multi-segment pattern as Wiltshire's CHIP116 (see
        # test_two_segments_sharing_a_prow_ref_get_distinct_source_ids below).
        # E.g. PathCode "0000/1" already covers two RouteCodes in the real data:
        # "0000/1/1" (Footpath) and "0000/1/3" (Bridleway).
        "prow_ref": record.get("PathCode"),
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
            archive.open("RightsOfWay.shp") as shp,
            archive.open("RightsOfWay.shx") as shx,
            archive.open("RightsOfWay.dbf") as dbf,
        ):
            reader = shapefile.Reader(shp=shp, shx=shx, dbf=dbf)
            return [
                (record.as_dict(), shape.points)
                for shape, record in zip(reader.shapes(), reader.records())
            ]


async def ingest() -> None:
    if not SHAPEFILE_ZIP.exists():
        raise FileNotFoundError(
            f"{SHAPEFILE_ZIP} not found. Download RightsOfWay.zip from Julie Edwards's "
            "email and place it there — see prow-open-data/source-data/README.md."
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
        f"Normalised {len(rows)} ways ({skipped} skipped — no geometry or unrecognised RouteStatu)"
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

    print(f"Ingested {len(rows)} Shropshire council ways.")
    await pool.close()


if __name__ == "__main__":
    asyncio.run(ingest())
