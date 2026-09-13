"""Ingest West Berkshire Council's Rights of Way shapefile into the council_ways table.

Fourth council after Wiltshire, Shropshire, and North Somerset (see ingest_wiltshire.py,
ingest_shropshire.py, ingest_north_somerset.py). Same shape as Shropshire/North Somerset,
not Wiltshire: no live API, just a static shapefile emailed directly by Stuart Higgins
(Definitive Map Officer). No timeline given for any future live feed. See
prow-open-data/source-data/west-berkshire/PROVENANCE.md for full provenance.

Source file: prow-open-data/source-data/west-berkshire/WBC-PROW-2026-08-12.zip (not
committed - gitignored per that repo's source-data/README.md; download from Stuart's
email if missing). Note the zip's own member filenames contain a literal comma
("WBC,PROW12thAug2026.shp" etc.) - not a typo here, that's genuinely how the council
exported it.

Licence: Open Government Licence v3 (OGL), confirmed directly by Stuart Higgins. Unlike
Shropshire/North Somerset, no specific attribution wording was given in his reply, so the
standard OGL acknowledgement is used instead of inventing a Crown Copyright line that was
never actually supplied. The real caveat wording he did give ("working list... provided
without prejudice to any other public rights of way that may be shown to exist...") is
recorded in full in PROVENANCE.md rather than duplicated into every row here, matching how
Shropshire's and North Somerset's caveats are handled.

Run manually for now: python -m scripts.ingest_west_berkshire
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
    / "west-berkshire"
    / "WBC-PROW-2026-08-12.zip"
)
SHAPEFILE_STEM = "WBC,PROW12thAug2026"
COUNCIL_NAME = "West Berkshire"
LICENCE = "OGL-3.0"
ATTRIBUTION = (
    "Data provided by West Berkshire Council under the Open Government Licence v3.0"
)

# West Berkshire's shapefile is in British National Grid (EPSG:27700), same as
# Shropshire's/North Somerset's - no server-side reprojection available, so it's
# done locally.
_TO_WGS84 = Transformer.from_crs("EPSG:27700", "EPSG:4326", always_xy=True)

# StatusDesc -> MOROW designation, confirmed 2026-09-13 against the actual shapefile:
# 3,060 records, exactly these 4 distinct values, none missing or unrecognised
# (Footpath 1838, Bridleway 507, Restricted Byway 231, BOAT 484) - matching the exact
# counts already recorded in PROVENANCE.md, same four categories as every other
# council ingested so far, different field name (StatusDesc, not Status/RouteStatu).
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


def _prow_ref(route_code: str) -> str:
    """Derives the shared PRoW reference from a segment's RouteCode.

    RouteCode is always "{parish prefix}/{RouteNo}/{RouteLinkN}" (confirmed
    2026-09-13: all 3,060 records split into exactly 3 "/"-separated parts) -
    RouteLinkN numbers individual segments within one path, so dropping it groups
    every segment belonging to the same PRoW back together, e.g. "ALDE/1/1",
    "ALDE/1/2", "ALDE/1/3", "ALDE/1/4" (four real segments in the actual data) all
    share prow_ref "ALDE/1". Same multi-segment grouping pattern as Wiltshire's
    CHIP116, Shropshire's PathCode, and North Somerset's PROW_Ref - see
    test_two_segments_sharing_a_prow_ref_get_distinct_source_ids below.
    """
    return "/".join(route_code.split("/")[:-1])


def normalise(record: dict, points_bng: list[tuple[float, float]]) -> dict | None:
    """Pure transform: one shapefile (attributes, points) pair -> one council_ways row.

    points_bng are raw British National Grid (easting, northing) points, as read
    straight off the shapefile - reprojection to WGS84 happens in here, not in the
    caller, so this stays a single testable unit like every other council's
    normalise().
    """
    designation = STATUS_TO_DESIGNATION.get(record.get("StatusDesc"))
    if designation is None or not points_bng:
        return None

    points_wgs84 = [
        _TO_WGS84.transform(easting, northing) for easting, northing in points_bng
    ]
    min_lon, min_lat, max_lon, max_lat = _bbox(points_wgs84)

    return {
        "council": COUNCIL_NAME,
        # RouteCode is unique per segment (verified 2026-09-13: 3060/3060 unique
        # across the full file) - same one-off-static-file caveat as every other
        # council's own source id: no guarantee a future re-export keeps these
        # values stable across ingestion runs.
        "source_id": record["RouteCode"],
        "prow_ref": _prow_ref(record["RouteCode"]),
        "designation": designation,
        # Wrapped in an outer list to match the established geometry_json
        # convention (a list of paths, even when there's only one) - every
        # consumer (osm_gap_finder.py, cluster_by_settlement.py) is written
        # against that shape.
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
            archive.open(f"{SHAPEFILE_STEM}.shp") as shp,
            archive.open(f"{SHAPEFILE_STEM}.shx") as shx,
            archive.open(f"{SHAPEFILE_STEM}.dbf") as dbf,
        ):
            reader = shapefile.Reader(shp=shp, shx=shx, dbf=dbf)
            return [
                (record.as_dict(), shape.points)
                for shape, record in zip(reader.shapes(), reader.records())
            ]


async def ingest() -> None:
    if not SHAPEFILE_ZIP.exists():
        raise FileNotFoundError(
            f"{SHAPEFILE_ZIP} not found. Download WBC-PROW-2026-08-12.zip from Stuart "
            "Higgins's email and place it there - see prow-open-data/source-data/README.md."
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
        f"Normalised {len(rows)} ways ({skipped} skipped - no geometry or unrecognised StatusDesc)"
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

    print(f"Ingested {len(rows)} West Berkshire council ways.")
    await pool.close()


if __name__ == "__main__":
    asyncio.run(ingest())
