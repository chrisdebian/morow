"""Ingest Wiltshire Council's Public Rights of Way FeatureServer into the
council_ways table.

Vertical-slice proof of concept for the council data augmentation layer
(see the PRoW Open Data project's roadmap, Part 7, and MOROW's own roadmap
Phase 4). Wiltshire only for now — a real multi-council ingestion pipeline
needs proper schema-normalisation design first, per the roadmap's own
"not yet designed in further technical detail" note.

Source: https://maps.wiltshire.gov.uk/arcgis/rest/services/OpenData/PublicRightsofWay/FeatureServer/0
Licence: Open Government Licence v3 + INSPIRE end-user licence (confirmed
2026-07-12 via the dataset's own Open Data Hub page).

Run manually for now: python -m scripts.ingest_wiltshire
"""

import asyncio
import sys
from pathlib import Path

import asyncpg
import httpx

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from app.config import get_settings  # noqa: E402

FEATURE_SERVER_URL = (
    "https://maps.wiltshire.gov.uk/arcgis/rest/services/"
    "OpenData/PublicRightsofWay/FeatureServer/0/query"
)
COUNCIL_NAME = "Wiltshire"
LICENCE = "OGL-3.0"
ATTRIBUTION = "Data provided by Wiltshire Council under the Open Government Licence v3.0"
PAGE_SIZE = 2000

# Wiltshire's own TYPE code -> MOROW designation, confirmed 2026-07-12
# against the FeatureServer's distinct TYPE/LYR_NAME values.
TYPE_TO_DESIGNATION = {
    "1": "byway_open_to_all_traffic",
    "2": "restricted_byway",
    "3": "public_bridleway",
    "4": "public_footpath",
}


def _bbox(paths: list[list[list[float]]]) -> tuple[float, float, float, float]:
    lons = [pt[0] for path in paths for pt in path]
    lats = [pt[1] for path in paths for pt in path]
    return min(lons), min(lats), max(lons), max(lats)


async def _fetch_page(
    client: httpx.AsyncClient, offset: int
) -> list[dict]:
    response = await client.get(
        FEATURE_SERVER_URL,
        params={
            "where": "1=1",
            "outFields": "OBJECTID,PARISH,TYPE,REF,PATHNO,LENGTH,LYR_NAME",
            "returnGeometry": "true",
            "outSR": "4326",
            "resultOffset": offset,
            "resultRecordCount": PAGE_SIZE,
            "f": "json",
        },
        timeout=30.0,
    )
    response.raise_for_status()
    body = response.json()
    if "error" in body:
        raise RuntimeError(f"ArcGIS error: {body['error']}")
    return body.get("features", [])


async def fetch_all_features() -> list[dict]:
    features: list[dict] = []
    offset = 0
    async with httpx.AsyncClient() as client:
        while True:
            page = await _fetch_page(client, offset)
            if not page:
                break
            features.extend(page)
            offset += len(page)
            if len(page) < PAGE_SIZE:
                break
    return features


def normalise(feature: dict) -> dict | None:
    attrs = feature["attributes"]
    geometry = feature.get("geometry")
    if not geometry or "paths" not in geometry:
        return None

    designation = TYPE_TO_DESIGNATION.get(attrs.get("TYPE"))
    if designation is None:
        return None

    paths = geometry["paths"]
    min_lon, min_lat, max_lon, max_lat = _bbox(paths)

    return {
        "council": COUNCIL_NAME,
        "source_id": str(attrs["OBJECTID"]),
        "prow_ref": attrs.get("REF"),
        "designation": designation,
        "geometry_json": paths,
        "bbox_min_lon": min_lon,
        "bbox_min_lat": min_lat,
        "bbox_max_lon": max_lon,
        "bbox_max_lat": max_lat,
        "licence": LICENCE,
        "attribution": ATTRIBUTION,
    }


async def ingest() -> None:
    import json

    settings = get_settings()
    pool = await asyncpg.create_pool(settings.database_url)

    print("Fetching Wiltshire PRoW features...")
    raw_features = await fetch_all_features()
    print(f"Fetched {len(raw_features)} raw features")

    rows = [
        r for f in raw_features if (r := normalise(f)) is not None
    ]
    skipped = len(raw_features) - len(rows)
    print(f"Normalised {len(rows)} ways ({skipped} skipped — no geometry or unrecognised TYPE)")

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

    print(f"Ingested {len(rows)} Wiltshire council ways.")
    await pool.close()


if __name__ == "__main__":
    asyncio.run(ingest())
