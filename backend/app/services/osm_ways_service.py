"""Answers /prow-ways from MOROW's own copy of the paths (Overpass option B, step 3).

See docs/overpass_option_b_design.md. Inside the imported area (Great Britain)
the `osm_ways` table is the only source, so an empty moor gets a real "no
paths" answer instead of an Overpass error (Chris, 2026-11-05). Outside it,
or before the first load, or if the database can't be read, the caller falls
back to today's Overpass route.

The answer has the same shape Overpass sends with `out geom` (`elements`,
each with `type`, `id`, `tags` and `geometry`), so no app update is needed.
"""

import json
import logging
import time

from ..database import get_pool

logger = logging.getLogger(__name__)

# Rough rectangles (min_lon, min_lat, max_lon, max_lat) covering the
# Geofabrik Great Britain extract and avoiding Ireland. A box must lie wholly
# inside one of them. Checked against the 2026-11-12 extract on 2026-11-13:
# Scilly and Shetland are in it; Northern Ireland, Donegal, the Channel
# Islands and the Isle of Man are not. Small gaps (e.g. the tip of Kintyre)
# just stay on Overpass, as today.
_IMPORTED_AREA = (
    (-5.8, 49.85, 1.8, 54.0),  # England and Wales (north to Morecambe Bay)
    (-6.5, 49.8, -5.8, 50.3),  # Isles of Scilly and west Cornwall
    (-5.2, 54.0, 1.8, 55.9),  # northern England, southern Scotland
    (-6.9, 55.35, 1.8, 60.9),  # Scotland north of Northern Ireland's coast
    (-8.7, 55.45, -6.9, 60.9),  # Outer Hebrides, clear of Donegal
)
# Inside a rectangle above but not in the extract, so never answered from it.
_NOT_IMPORTED = ((-4.9, 54.0, -4.25, 54.45),)  # Isle of Man

# Design decision 3: a safety limit per answer, PRoW-tagged ways first.
MAX_WAYS = 25_000

_HAS_DATA_TTL_SECONDS = 300.0
_has_data: tuple[float, bool] | None = None

_ANSWER_SQL = """
WITH hits AS (
    SELECT osm_way_id, tags, geometry
    FROM osm_ways
    WHERE box(point(min_lon, min_lat), point(max_lon, max_lat))
          && box(point($1, $2), point($3, $4))
    ORDER BY (tags ? 'designation' OR tags ? 'prow_ref') DESC
    LIMIT $5 + 1
)
SELECT
    (SELECT count(*) FROM hits) AS n,
    json_build_object(
        'elements',
        coalesce(
            (SELECT json_agg(json_build_object(
                'type', 'way', 'id', osm_way_id,
                'tags', tags, 'geometry', geometry))
             FROM (SELECT * FROM hits LIMIT $5) AS kept),
            '[]'::json)
    )::text AS body
"""


def _overlaps(a: tuple[float, ...], b: tuple[float, ...]) -> bool:
    return a[0] < b[2] and b[0] < a[2] and a[1] < b[3] and b[1] < a[3]


def in_imported_area(
    min_lon: float, min_lat: float, max_lon: float, max_lat: float
) -> bool:
    """True if the box lies wholly inside the area the table covers."""
    box = (min_lon, min_lat, max_lon, max_lat)
    if any(_overlaps(box, hole) for hole in _NOT_IMPORTED):
        return False
    return any(
        r[0] <= min_lon and r[1] <= min_lat and max_lon <= r[2] and max_lat <= r[3]
        for r in _IMPORTED_AREA
    )


async def _table_has_data() -> bool:
    """Whether the first load has happened. Remembered for a few minutes."""
    global _has_data
    now = time.monotonic()
    if _has_data is not None and now - _has_data[0] < _HAS_DATA_TTL_SECONDS:
        return _has_data[1]
    pool = await get_pool()
    has = bool(await pool.fetchval("SELECT EXISTS (SELECT 1 FROM osm_ways)"))
    _has_data = (now, has)
    return has


async def answer_from_table(
    min_lon: float, min_lat: float, max_lon: float, max_lat: float
) -> dict | None:
    """The answer for this box from `osm_ways`, or None to use Overpass instead.

    None means: outside the imported area, the table is still empty, or the
    database couldn't be read (logged). Never raises.
    """
    if not in_imported_area(min_lon, min_lat, max_lon, max_lat):
        return None
    try:
        if not await _table_has_data():
            return None
        pool = await get_pool()
        row = await pool.fetchrow(
            _ANSWER_SQL, min_lon, min_lat, max_lon, max_lat, MAX_WAYS
        )
    except Exception as exc:  # fall back to Overpass rather than fail
        logger.warning("osm_ways read failed, using Overpass: %r", exc)
        return None
    if row["n"] > MAX_WAYS:
        logger.warning(
            "osm_ways answer hit the %d-way limit for box %s",
            MAX_WAYS,
            (min_lon, min_lat, max_lon, max_lat),
        )
    return json.loads(row["body"])
