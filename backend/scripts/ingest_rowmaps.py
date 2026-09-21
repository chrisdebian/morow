"""Generic ingestion of any authority's Rights of Way data from Rowmaps
(rowmaps.com) into the council_ways table.

Scoped 2026-09-14 in response to a real gap: 144 of 161 England & Wales authorities
are already confirmed open-licence (prow-open-data/council-open-data-tracker.md), but
only 5 had ever been ingested directly, each needing its own genuinely bespoke
~200-line script (Wiltshire's ArcGIS FeatureServer, Shropshire's shapefile,
Enfield's three-layer MapInfo TAB). Rowmaps republishes 149 of the 161 authorities in
one consistent GeoJSON shape per authority, verified directly against live data
(Shropshire and West Berkshire) before writing this: same Name/Description/geometry
shape both times, geometry already WGS84 (no reprojection needed), and full
per-authority attribution/caveat text embedded in the data itself rather than needing
separate hand-tracking. This one script replaces up to 139 more bespoke ones -
parameterised by authority code, not rewritten per authority.

Source: https://rowmaps.com/jsons/<CODE>/mutated{1,2,3,4}.json - one file per
designation, in a fixed order confirmed across two authorities (Footpath/Bridleway/
Restricted Byway/BOAT), each feature's own Description field's leading type code
(Fo/Br/Re/BO) cross-checked against that expected order as a safety net.

Vertical slice run 2026-09-14 against Shropshire specifically, because it is one of
the two authorities (with West Berkshire) already ingested directly - giving a real
verified number (14,053 ways) to diff this pipeline's output against, rather than
trusting Rowmaps blind for an authority with nothing to compare it to.

Licence: Rowmaps only lists authorities it has independently confirmed OGL (or
OGL-equivalent) for - see council-open-data-tracker.md, which cross-checks Rowmaps
against Robert Whittaker's own catalogue for exactly this reason.

Run manually: python -m scripts.ingest_rowmaps --authority-code SH --council Shropshire
"""

import argparse
import asyncio
import json
import re
import sys
from datetime import date, datetime, timezone
from pathlib import Path

import asyncpg
import httpx

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from app.config import get_settings  # noqa: E402

LICENCE = "OGL-3.0"

# Fixed order confirmed across two real authorities (Shropshire, West Berkshire) -
# every mutated<N>.json file's own features carry a matching Description type-code
# prefix, cross-checked in normalise() as a safety net rather than trusted blindly.
DESIGNATION_BY_FILE_INDEX = {
    1: ("public_footpath", "Fo"),
    2: ("public_bridleway", "Br"),
    3: ("restricted_byway", "Re"),
    4: ("byway_open_to_all_traffic", "BO"),
}


def _bbox(points: list[tuple[float, float]]) -> tuple[float, float, float, float]:
    lons = [p[0] for p in points]
    lats = [p[1] for p in points]
    return min(lons), min(lats), max(lons), max(lats)


def _prow_ref(name: str) -> str | None:
    """Reconstructs a council-style path reference from Rowmaps' own Name field.

    Name is "<authority>|<path_group>|<segment_group>/<segment_index>", e.g.
    "SH|0000|1/1" or "WB|ALDE|1/3". The middle field is NOT always numeric - Shropshire
    uses "0000", West Berkshire uses "ALDE" (a parish code) - confirmed by comparing
    both authorities directly before writing this, so it's kept as an opaque string,
    never parsed as an int. Reconstructing "<path_group>/<segment_group>" from
    "SH|0000|1/1" gives "0000/1" - Shropshire's own PathCode convention exactly (see
    ingest_shropshire.py's normalise(), which groups on this same "0000/1" value from
    the council's own direct shapefile).
    """
    parts = name.split("|")
    if len(parts) != 3:
        return None
    _authority, path_group, segment = parts
    segment_group = segment.split("/")[0]
    return f"{path_group}/{segment_group}"


def normalise(
    feature: dict, council: str, expected_designation: str, expected_type_code: str
) -> dict | None:
    """Pure transform: one Rowmaps GeoJSON feature -> one council_ways row.

    attribution is passed in already-extracted (the one non-empty Attribution string
    found across the authority's features - see extract_attribution()), not read from
    this feature directly, since most individual features carry a blank Attribution
    and only a handful actually hold the real text.
    """
    props = feature.get("properties", {})
    name = props.get("Name")
    description = props.get("Description")
    geometry = feature.get("geometry", {})
    coordinates = geometry.get("coordinates")

    if (
        not name
        or not description
        or geometry.get("type") != "LineString"
        or not coordinates
    ):
        return None

    if len(coordinates) < 2:
        # Real data quality issue found 2026-09-14 checking Swindon: a genuine
        # zero-length, single-point "LineString" in the source (start == end
        # coordinate, length 0 in Description). A single point can't be rendered
        # as a path and would otherwise reach council_ways as a degenerate
        # geometry_json entry - skip it rather than write something the map
        # layer can't draw.
        return None

    desc_parts = description.split("|")
    if len(desc_parts) < 2 or desc_parts[0] != expected_type_code:
        # Type code doesn't match the file it came from - either a Rowmaps data
        # surprise or a future authority with a different file order. Skip rather
        # than silently mis-designate a way.
        return None

    source_id = desc_parts[1]
    prow_ref = _prow_ref(name)
    points = [(float(lon), float(lat)) for lon, lat in coordinates]
    min_lon, min_lat, max_lon, max_lat = _bbox(points)

    return {
        "council": council,
        "source_id": source_id,
        "prow_ref": prow_ref,
        "designation": expected_designation,
        "geometry_json": [points],
        "bbox_min_lon": min_lon,
        "bbox_min_lat": min_lat,
        "bbox_max_lon": max_lon,
        "bbox_max_lat": max_lat,
        "licence": LICENCE,
    }


_MONTH_NAMES = {
    "january": 1,
    "february": 2,
    "march": 3,
    "april": 4,
    "may": 5,
    "june": 6,
    "july": 7,
    "august": 8,
    "september": 9,
    "october": 10,
    "november": 11,
    "december": 12,
}

# Ordinal day + month name + year, e.g. "21st July 2025" or "8th March 2013".
_DATE_RE = re.compile(
    r"date of this data is (\d{1,2})(?:st|nd|rd|th)?\s+([A-Za-z]+)\s+(\d{4})"
)

# A handful of authorities (e.g. Trafford) only give a quarter, e.g. "Q1 2015".
_QUARTER_RE = re.compile(r"date of this data is Q([1-4])\s+(\d{4})")
_QUARTER_START_MONTH = {"1": 1, "2": 4, "3": 7, "4": 10}


def parse_source_updated_at(attribution: str) -> date | None:
    """Extracts Rowmaps' own "date of this data is ..." sentence, embedded in
    every authority's attribution text, into a real date - the region-
    download feature's "Data last updated" caption needs this per authority,
    and the source_updated_at schema column has existed since the original
    council_ways migration but was never actually populated for Rowmaps-
    sourced authorities. Not every authority gives day precision - a few only
    give a quarter, approximated here to that quarter's first day. Anything
    unrecognised is left as None rather than guessed at.
    """
    match = _DATE_RE.search(attribution)
    if match:
        day, month_name, year = match.groups()
        month = _MONTH_NAMES.get(month_name.lower())
        if month is not None:
            try:
                return date(int(year), month, int(day))
            except ValueError:
                return None

    match = _QUARTER_RE.search(attribution)
    if match:
        quarter, year = match.groups()
        return date(int(year), _QUARTER_START_MONTH[quarter], 1)

    return None


def date_to_utc_midnight(d: date) -> datetime:
    """Converts a plain date to an explicit UTC midnight datetime before it
    reaches asyncpg/council_ways' timestamptz column.

    Passing a naive date straight through is a real bug, not a hypothetical
    one - confirmed against a disposable DB on a BST (UTC+1) machine: asyncpg
    treated the naive date as local midnight, storing it as 23:00 UTC the
    previous day. Being explicit here means the result is identical
    regardless of what timezone the script happens to run in, dev machine or
    production server alike.
    """
    return datetime(d.year, d.month, d.day, tzinfo=timezone.utc)


def extract_attribution(features: list[dict]) -> str | None:
    """Finds the one non-empty Attribution string among an authority's features.

    Confirmed 2026-09-14 against real Shropshire (10,982 features) and West
    Berkshire (1,837 features) data: almost every feature has a blank Attribution,
    but the small number that don't all carry byte-identical text - the authority's
    full licence/caveat wording, already embedded by Rowmaps, not something this
    pipeline needs to hand-track per authority the way the direct-ingestion scripts
    do.
    """
    for feature in features:
        attribution = feature.get("properties", {}).get("Attribution")
        if attribution:
            return attribution
    return None


async def fetch_file(
    client: httpx.AsyncClient, authority_code: str, index: int
) -> dict:
    url = f"https://rowmaps.com/jsons/{authority_code}/mutated{index}.json"
    response = await client.get(url, follow_redirects=True, timeout=60.0)
    response.raise_for_status()
    return response.json()


async def fetch_and_normalise(
    authority_code: str, council: str
) -> tuple[list[dict], str | None, int]:
    """Fetches all 4 designation files and normalises them. Returns (rows,
    attribution, raw_feature_count) - raw_feature_count is for reporting skips,
    same shape as every other ingest_*.py script's own console output.
    """
    rows: list[dict] = []
    attribution: str | None = None
    raw_count = 0

    async with httpx.AsyncClient() as client:
        for index, (designation, type_code) in DESIGNATION_BY_FILE_INDEX.items():
            print(f"Fetching mutated{index}.json ({designation})...")
            data = await fetch_file(client, authority_code, index)
            features = data.get("features", [])
            raw_count += len(features)

            if attribution is None:
                attribution = extract_attribution(features)

            for feature in features:
                row = normalise(feature, council, designation, type_code)
                if row is not None:
                    rows.append(row)

    return rows, attribution, raw_count


async def ingest(authority_code: str, council: str, write_to_db: bool) -> None:
    rows, attribution, raw_count = await fetch_and_normalise(authority_code, council)
    skipped = raw_count - len(rows)
    print(f"Read {raw_count} raw features across 4 designation files")
    print(f"Normalised {len(rows)} ways ({skipped} skipped)")
    print(f"Attribution: {attribution!r}")

    if not write_to_db:
        print(
            "Dry run only (--write-to-db not passed) - nothing written to the database."
        )
        return

    if attribution is None:
        raise ValueError(
            f"No attribution text found for {council} - refusing to write without it "
            "(every other ingested council carries one, see extract_attribution())."
        )

    source_updated_at = parse_source_updated_at(attribution)
    print(f"Source data date: {source_updated_at}")
    source_updated_at_utc = (
        date_to_utc_midnight(source_updated_at)
        if source_updated_at is not None
        else None
    )

    for row in rows:
        row["attribution"] = attribution
        row["source_updated_at"] = source_updated_at_utc

    settings = get_settings()
    pool = await asyncpg.create_pool(settings.database_url)

    async with pool.acquire() as conn:
        async with conn.transaction():
            await conn.execute("DELETE FROM council_ways WHERE council = $1", council)
            for row in rows:
                await conn.execute(
                    """
                    INSERT INTO council_ways
                        (council, source_id, prow_ref, designation, geometry_json,
                         bbox_min_lon, bbox_min_lat, bbox_max_lon, bbox_max_lat,
                         licence, attribution, source_updated_at)
                    VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)
                    ON CONFLICT (council, source_id) DO UPDATE SET
                        prow_ref = EXCLUDED.prow_ref,
                        designation = EXCLUDED.designation,
                        geometry_json = EXCLUDED.geometry_json,
                        bbox_min_lon = EXCLUDED.bbox_min_lon,
                        bbox_min_lat = EXCLUDED.bbox_min_lat,
                        bbox_max_lon = EXCLUDED.bbox_max_lon,
                        bbox_max_lat = EXCLUDED.bbox_max_lat,
                        licence = EXCLUDED.licence,
                        attribution = EXCLUDED.attribution,
                        source_updated_at = EXCLUDED.source_updated_at,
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
                    row["source_updated_at"],
                )

    print(f"Ingested {len(rows)} {council} council ways.")
    await pool.close()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--authority-code",
        required=True,
        help="Rowmaps 2-letter authority code, e.g. SH",
    )
    parser.add_argument(
        "--council", required=True, help="Council display name, e.g. Shropshire"
    )
    parser.add_argument(
        "--write-to-db",
        action="store_true",
        help="Actually write to council_ways. Without this, fetches and normalises only.",
    )
    args = parser.parse_args()
    asyncio.run(ingest(args.authority_code, args.council, args.write_to_db))


if __name__ == "__main__":
    main()
