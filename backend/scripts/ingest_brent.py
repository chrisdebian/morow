"""Ingest the London Borough of Brent's Rights of Way data into the council_ways table.

Brent isn't on Rowmaps (see ingest_rowmaps.py) and has no download of its own. Its
Highway Searches team pointed to Natural England's Green Infrastructure Map instead,
so this reads a GeoJSON file saved from that map's WFS:

    server  https://geoserver20.esdm.co.uk/negim/ows
    layer   negim:prow-network-2026-1
    fields  authority, AccessType, route_id (the ones this script uses)

Checked by hand 2026-11-09: 97 footpath sections, 16.4 km, labelled "Brent Rights of
Way". Natural England gives "collated 2023" as the source date; Brent's own date is
unknown, so source_updated_at is left empty.

**Written 2027-01-01 without a copy of the data**, from the notes of that check and
made-up samples. The exact spelling of the values is therefore unconfirmed, so anything
unexpected is reported or refused rather than guessed at. Do a dry run on the real file,
and compare it with the 97 sections above, before using --write-to-db.

Path numbers: route_id is empty for Brent, so prow_ref is always None (the column, API,
app and gap finder all allow that). If a later release fills route_id, the script says
so but still doesn't use it: a GIS link number isn't necessarily the path's legal
number. Brent's own web map shows the real numbers, reusable on the same licence, but
they have to be read by hand.

Source file: prow-open-data/source-data/brent/Brent-PROW.geojson (gitignored there, like
every council's raw data). Save it as GeoJSON in British National Grid
(srsName=EPSG:27700); any other projection is refused by the bounds check below.

Licence: Open Government Licence v3.0 (OGL), confirmed directly by Brent Council
(Highway Searches, 2026-11-20). Natural England publishes the dataset under the same
licence and asks for its own acknowledgement, so ATTRIBUTION carries both.

Run manually for now (a dry run unless --write-to-db is given):
python -m scripts.ingest_brent
"""

import argparse
import asyncio
import json
import re
import sys
from collections import Counter
from pathlib import Path

import asyncpg
from pyproj import Transformer

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from app.config import get_settings

# Sibling-repo layout on this machine: ~/dev/MOROW/ next to ~/dev/prow-open-data/.
SOURCE_FILE = (
    Path(__file__).resolve().parent.parent.parent.parent
    / "prow-open-data"
    / "source-data"
    / "brent"
    / "Brent-PROW.geojson"
)
COUNCIL_NAME = "Brent"
LICENCE = "OGL-3.0"
ATTRIBUTION = (
    "Data provided by Brent Council under the Open Government Licence v3.0. "
    "Contains data supplied by Ordnance Survey; © Natural England"
)

_TO_WGS84 = Transformer.from_crs("EPSG:27700", "EPSG:4326", always_xy=True)

# A generous box round the borough, in British National Grid metres. Catches a file
# saved in degrees or with easting and northing swapped, both easy mistakes with WFS.
_MIN_EASTING, _MAX_EASTING = 514_000, 528_000
_MIN_NORTHING, _MAX_NORTHING = 180_000, 193_000

# AccessType -> MOROW designation, compared in lower case. Only footpaths were seen in
# Brent's data; the rest are the other legal classes, in case a later release adds them.
ACCESS_TYPE_TO_DESIGNATION = {
    "footpath": "public_footpath",
    "public footpath": "public_footpath",
    "bridleway": "public_bridleway",
    "public bridleway": "public_bridleway",
    "restricted byway": "restricted_byway",
    "boat": "byway_open_to_all_traffic",
    "byway open to all traffic": "byway_open_to_all_traffic",
}


def _bbox(points: list[tuple[float, float]]) -> tuple[float, float, float, float]:
    lons = [p[0] for p in points]
    lats = [p[1] for p in points]
    return min(lons), min(lats), max(lons), max(lats)


def _extract_paths(geometry: dict | None) -> list[list[tuple[float, float]]]:
    """Normalises a GeoJSON LineString/MultiLineString into a list of paths.

    Any height value is dropped, and so are empty parts.
    """
    if geometry is None:
        return []
    if geometry["type"] == "LineString":
        parts = [geometry["coordinates"]]
    elif geometry["type"] == "MultiLineString":
        parts = geometry["coordinates"]
    else:
        return []
    return [[(point[0], point[1]) for point in part] for part in parts if part]


def _is_brent(authority: str | None) -> bool:
    """True for "Brent" as a whole word, so Brentwood (Essex) doesn't match."""
    return re.search(r"\bbrent\b", authority or "", re.IGNORECASE) is not None


def _check_within_brent(paths_bng: list[list[tuple[float, float]]]) -> None:
    for path in paths_bng:
        for easting, northing in path:
            if not (
                _MIN_EASTING <= easting <= _MAX_EASTING
                and _MIN_NORTHING <= northing <= _MAX_NORTHING
            ):
                raise ValueError(
                    f"Point ({easting}, {northing}) is outside Brent in British "
                    "National Grid - was the file saved with srsName=EPSG:27700?"
                )


def normalise(feature: dict) -> dict | None:
    """Pure transform: one GeoJSON feature -> one council_ways row.

    Returns None for another authority's feature, an unrecognised AccessType or missing
    geometry. Raises ValueError for a Brent feature with coordinates outside Brent or
    with no id, as either means the file itself is wrong.
    """
    properties = feature["properties"]
    if not _is_brent(properties.get("authority")):
        return None

    access_type = (properties.get("AccessType") or "").strip().lower()
    designation = ACCESS_TYPE_TO_DESIGNATION.get(access_type)
    paths_bng = _extract_paths(feature.get("geometry"))
    if designation is None or not paths_bng:
        return None

    _check_within_brent(paths_bng)
    if not feature.get("id"):
        raise ValueError("Feature has no id, so its row couldn't be told apart")

    paths_wgs84 = [
        [_TO_WGS84.transform(easting, northing) for easting, northing in path]
        for path in paths_bng
    ]
    min_lon, min_lat, max_lon, max_lat = _bbox(
        [point for path in paths_wgs84 for point in path]
    )

    return {
        "council": COUNCIL_NAME,
        # The WFS server's own feature id. Not known to stay the same between
        # downloads, as with every other council's one-off file.
        "source_id": str(feature["id"]),
        "prow_ref": None,
        "designation": designation,
        "geometry_json": paths_wgs84,
        "bbox_min_lon": min_lon,
        "bbox_min_lat": min_lat,
        "bbox_max_lon": max_lon,
        "bbox_max_lat": max_lat,
        "licence": LICENCE,
        "attribution": ATTRIBUTION,
    }


def normalise_all(features: list[dict]) -> list[dict]:
    """Normalises every feature, refusing an empty result or a repeated source_id.

    A repeat would silently overwrite a row through the (council, source_id) upsert,
    and an empty result would delete Brent's existing rows and put nothing back.
    """
    rows = [r for feature in features if (r := normalise(feature)) is not None]
    if not rows:
        raise ValueError("No Brent rights of way found in the file")

    counts = Counter(row["source_id"] for row in rows)
    repeated = sorted(source_id for source_id, n in counts.items() if n > 1)
    if repeated:
        raise ValueError(f"Repeated feature ids: {', '.join(repeated[:5])}")
    return rows


def print_summary(features: list[dict], rows: list[dict]) -> None:
    """Prints what to compare with the known facts before writing anything."""
    print(f"Normalised {len(rows)} ways ({len(features) - len(rows)} skipped)")
    for field in ("authority", "AccessType"):
        values = Counter(f["properties"].get(field) for f in features)
        print(f"  {field} values: {dict(values)}")
    print(f"  designations: {dict(Counter(row['designation'] for row in rows))}")

    with_route_id = sum(
        1
        for f in features
        if _is_brent(f["properties"].get("authority"))
        and f["properties"].get("route_id")
    )
    if with_route_id:
        print(
            f"  NOTE: {with_route_id} Brent features now have a route_id. Not used: "
            "check whether it's the path number before changing that."
        )


async def ingest(source_file: Path, write_to_db: bool) -> None:
    if not source_file.exists():
        raise FileNotFoundError(
            f"{source_file} not found. Save Brent's features from Natural England's "
            "WFS there first - see this script's docstring."
        )

    print(f"Reading {source_file}...")
    features = json.loads(source_file.read_text(encoding="utf-8"))["features"]
    print(f"Read {len(features)} raw features")

    rows = normalise_all(features)
    print_summary(features, rows)

    if not write_to_db:
        print(
            "Dry run only (--write-to-db not passed) - nothing written to the database."
        )
        return

    settings = get_settings()
    pool = await asyncpg.create_pool(settings.database_url)

    async with pool.acquire() as conn, conn.transaction():
        await conn.execute("DELETE FROM council_ways WHERE council = $1", COUNCIL_NAME)
        for row in rows:
            # No ON CONFLICT clause, unlike the older scripts: the rows were just
            # deleted and normalise_all() has already refused repeated ids.
            await conn.execute(
                """
                INSERT INTO council_ways
                    (council, source_id, prow_ref, designation, geometry_json,
                     bbox_min_lon, bbox_min_lat, bbox_max_lon, bbox_max_lat,
                     licence, attribution)
                VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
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

    print(f"Ingested {len(rows)} Brent council ways.")
    await pool.close()


def main() -> None:
    parser = argparse.ArgumentParser(description="Ingest Brent's rights of way.")
    parser.add_argument(
        "--file", type=Path, default=SOURCE_FILE, help="Saved GeoJSON file to read"
    )
    parser.add_argument(
        "--write-to-db",
        action="store_true",
        help="Actually write to council_ways. Without this, reads and normalises only.",
    )
    args = parser.parse_args()
    asyncio.run(ingest(args.file, args.write_to_db))


if __name__ == "__main__":
    main()
