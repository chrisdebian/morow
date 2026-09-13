"""Ingest the London Borough of Enfield's Rights of Way data into the council_ways table.

Fifth council after Wiltshire, Shropshire, North Somerset, and West Berkshire (see
ingest_wiltshire.py, ingest_shropshire.py, ingest_north_somerset.py,
ingest_west_berkshire.py), and a genuinely different ingestion shape, not a copy with
the file swapped: every other council so far has been a single ESRI shapefile with one
"Status"-style field selecting the designation. Enfield's export
(`Enfield-DefinitivePROW-2026-08-24.zip`) is **MapInfo TAB format**, split into three
separate layers - `footpaths_2001_tt`, `bridleways_2001_tt`, `boats_2001_tt` - with the
designation implied by *which layer* a feature is in, not a field value inside it.
`pyshp` (used by every other council's script) can't read MapInfo TAB at all, so this
reads each layer via `ogr2ogr` (GDAL must be installed - confirmed present via
`ogrinfo`/`ogr2ogr` when this council's data was originally verified, see
PROVENANCE.md), converting straight from the zip (`/vsizip/`, no extraction to disk) to
GeoJSON in the source British National Grid coordinates (`-a_srs EPSG:27700` only
*assigns* that CRS label - the TAB file's own "unnamed" projected CRS already matches
EPSG:27700's parameters exactly, confirmed 2026-08-24, so no reprojection happens at this
step). Reprojection to WGS84 then happens in Python via `pyproj`, same as every other
council, keeping `normalise()` a pure, GDAL-free, unit-testable function.

Each layer also uses different field-name casing for the same concepts (`code`/`Number`
in footpaths vs `CODE`/`NUMBER` in bridleways/boats) - see LAYER_CONFIG. Neither `code`/
`CODE` corresponds to a designation or exclusion signal (confirmed 2026-09-13: values
are ALL/NEW/CH/blank in footpaths, entirely blank in bridleways/boats, and PROVENANCE.md
records no meaning given for it by the council) - it's ignored here rather than guessed
at. `KEYVAL` (the natural per-segment id) is genuinely blank for 10 of 338 footpath
records - those fall back to a `number-<NUMBER>` synthetic id, verified collision-free
against every populated KEYVAL in the same layer (KEYVAL values are always prefixed,
e.g. "FOOTPA12", never a bare number). `NUMBER` groups multiple segments of one path
(confirmed 2026-09-13: 11 real footpath NUMBER values cover 2-3 KEYVAL segments each) -
same multi-segment pattern as every other council's prow_ref grouping field. There is no
council-supplied path-reference format (unlike Wiltshire's CHIP116/Shropshire's PathCode
style references) - `prow_ref` here is synthesised as `<FP|BR|BOAT><NUMBER>`, a
reasonable but invented convention, not confirmed against how Enfield's own definitive
map documents actually cite these paths. Worth checking with Gulcan Orak if this ever
needs to match an official reference exactly.

Source file: prow-open-data/source-data/enfield/Enfield-DefinitivePROW-2026-08-24.zip
(not committed - gitignored per that repo's source-data/README.md; download from
Gulcan Orak's email if missing).

Licence: Open Government Licence v3.0 (OGL), confirmed directly by Gulcan Orak (Senior
Transport Policy Officer). Unlike West Berkshire, a specific attribution IS required:
"Please acknowledge the London Borough of Enfield as the source of the information when
re-using the data" (her own wording, quoted in full in PROVENANCE.md).

Run manually for now: python -m scripts.ingest_enfield
"""

import asyncio
import json
import subprocess
import sys
from pathlib import Path

import asyncpg
from pyproj import Transformer

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from app.config import get_settings  # noqa: E402

# Sibling-repo layout on this machine: ~/dev/MOROW/ next to ~/dev/prow-open-data/.
SOURCE_ZIP = (
    Path(__file__).resolve().parent.parent.parent.parent
    / "prow-open-data"
    / "source-data"
    / "enfield"
    / "Enfield-DefinitivePROW-2026-08-24.zip"
)
COUNCIL_NAME = "Enfield"
LICENCE = "OGL-3.0"
ATTRIBUTION = "London Borough of Enfield"

# Enfield's TAB layers are in an "unnamed" projected CRS whose parameters match British
# National Grid (EPSG:27700) exactly - confirmed via ogrinfo 2026-08-24, same as every
# other council ingested so far.
_TO_WGS84 = Transformer.from_crs("EPSG:27700", "EPSG:4326", always_xy=True)

# One row per TAB layer in the source zip - designation comes from which layer a
# feature is in, not a field value (unlike every other council's single-layer
# Status-field shapefile). Field names are case-sensitive and genuinely differ between
# footpaths and the other two layers - confirmed via ogrinfo 2026-09-13, not a typo.
LAYER_CONFIG = {
    "footpaths_2001_tt": {
        "designation": "public_footpath",
        "prow_prefix": "FP",
        "keyval_field": "KEYVAL",
        "number_field": "Number",
    },
    "bridleways_2001_tt": {
        "designation": "public_bridleway",
        "prow_prefix": "BR",
        "keyval_field": "KEYVAL",
        "number_field": "NUMBER",
    },
    "boats_2001_tt": {
        "designation": "byway_open_to_all_traffic",
        "prow_prefix": "BOAT",
        "keyval_field": "KEYVAL",
        "number_field": "NUMBER",
    },
}


def _bbox(points: list[tuple[float, float]]) -> tuple[float, float, float, float]:
    lons = [p[0] for p in points]
    lats = [p[1] for p in points]
    return min(lons), min(lats), max(lons), max(lats)


def _extract_paths(geometry: dict) -> list[list[tuple[float, float]]]:
    """Normalises a GeoJSON LineString/MultiLineString into a list of paths.

    Confirmed 2026-09-13: 4 of 338 real footpath features are MultiLineString (one
    path made of disconnected segments), the rest LineString - both need handling,
    not just the common case.
    """
    if geometry["type"] == "LineString":
        return [[(x, y) for x, y in geometry["coordinates"]]]
    if geometry["type"] == "MultiLineString":
        return [[(x, y) for x, y in part] for part in geometry["coordinates"]]
    return []


def dedupe_source_ids(rows: list[dict]) -> list[dict]:
    """Appends a "-2", "-3", ... suffix to every row after the first sharing a
    source_id.

    Needed because KEYVAL - normally a reliable per-segment id - is itself
    duplicated for one real pair of records (2026-09-13: both "BRIDLE7", NUMBER
    330, genuinely different LOCATION text and geometry, not an exact duplicate
    row) - unlike every other council ingested so far, where the segment-id field
    really was unique. Kept as a separate post-processing pass rather than baked
    into normalise() so that function stays a pure single-record transform, same
    shape as every other council's.
    """
    seen: dict[str, int] = {}
    deduped = []
    for row in rows:
        source_id = row["source_id"]
        seen[source_id] = seen.get(source_id, 0) + 1
        if seen[source_id] > 1:
            row = {**row, "source_id": f"{source_id}-{seen[source_id]}"}
        deduped.append(row)
    return deduped


def normalise(
    layer: str, record: dict, paths_bng: list[list[tuple[float, float]]]
) -> dict | None:
    """Pure transform: one TAB layer's (attributes, paths) pair -> one council_ways row.

    paths_bng are raw British National Grid (easting, northing) points, grouped into
    one or more paths per feature - reprojection to WGS84 happens in here, not in the
    caller, so this stays a single testable unit like every other council's
    normalise().
    """
    config = LAYER_CONFIG.get(layer)
    if config is None or not paths_bng or not any(paths_bng):
        return None

    keyval = record.get(config["keyval_field"]) or ""
    number = record[config["number_field"]]
    # KEYVAL is blank for a real minority of records (10/338 in footpaths) - falls back
    # to the layer's own NUMBER field, verified unique among those blanks (2026-09-13)
    # and never colliding with a real KEYVAL (those are always letter-prefixed).
    source_id = f"{layer}:{keyval}" if keyval else f"{layer}:number-{number}"

    paths_wgs84 = [
        [_TO_WGS84.transform(easting, northing) for easting, northing in path]
        for path in paths_bng
    ]
    all_points = [point for path in paths_wgs84 for point in path]
    min_lon, min_lat, max_lon, max_lat = _bbox(all_points)

    return {
        "council": COUNCIL_NAME,
        "source_id": source_id,
        "prow_ref": f"{config['prow_prefix']}{number}",
        "designation": config["designation"],
        "geometry_json": paths_wgs84,
        "bbox_min_lon": min_lon,
        "bbox_min_lat": min_lat,
        "bbox_max_lon": max_lon,
        "bbox_max_lat": max_lat,
        "licence": LICENCE,
        "attribution": ATTRIBUTION,
    }


def read_tab_layer(
    zip_path: Path, layer: str
) -> list[tuple[dict, list[list[tuple[float, float]]]]]:
    """Reads one MapInfo TAB layer straight out of the zip via ogr2ogr, no extraction
    to disk - GDAL must be installed (`ogr2ogr` on PATH)."""
    vsi_path = f"/vsizip/{zip_path}/{layer}.TAB"
    result = subprocess.run(
        ["ogr2ogr", "-f", "GeoJSON", "/vsistdout/", vsi_path, "-a_srs", "EPSG:27700"],
        capture_output=True,
        text=True,
        check=True,
    )
    data = json.loads(result.stdout)
    return [
        (feature["properties"], _extract_paths(feature["geometry"]))
        for feature in data["features"]
    ]


async def ingest() -> None:
    if not SOURCE_ZIP.exists():
        raise FileNotFoundError(
            f"{SOURCE_ZIP} not found. Download Enfield-DefinitivePROW-2026-08-24.zip "
            "from Gulcan Orak's email and place it there - see "
            "prow-open-data/source-data/README.md."
        )

    rows: list[dict] = []
    for layer in LAYER_CONFIG:
        print(f"Reading {layer} from {SOURCE_ZIP}...")
        raw_features = read_tab_layer(SOURCE_ZIP, layer)
        print(f"  read {len(raw_features)} raw features")
        layer_rows = [
            r
            for record, paths in raw_features
            if (r := normalise(layer, record, paths)) is not None
        ]
        print(
            f"  normalised {len(layer_rows)} ways ({len(raw_features) - len(layer_rows)} skipped)"
        )
        rows.extend(layer_rows)

    rows = dedupe_source_ids(rows)
    print(f"Normalised {len(rows)} ways total across all three layers")

    settings = get_settings()
    pool = await asyncpg.create_pool(settings.database_url)

    async with pool.acquire() as conn, conn.transaction():
        await conn.execute("DELETE FROM council_ways WHERE council = $1", COUNCIL_NAME)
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

    print(f"Ingested {len(rows)} Enfield council ways.")
    await pool.close()


if __name__ == "__main__":
    asyncio.run(ingest())
