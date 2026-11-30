"""Build the osm_ways dump from a Geofabrik extract (Overpass option B, step 2).

Runs on the UM700, never on the 1 GB server: filtering Great Britain needs
about 4.3 GB of RAM and 10 minutes. Daytime only (fan noise).

It keeps exactly the ways the live Overpass query in
app/services/overpass_service.py asks for, loads them into `osm_ways_new` on
a local Postgres (the dev container in docker-compose.dev.yml), builds the
GiST index and writes a `pg_dump -Fc` file of that table. The server's
refresh script (step 4, scripts/refresh_osm_ways.sh) loads the dump and
swaps the table into place. The extract's date is stored as the table's
comment (`extract_date=...`), so it travels inside the dump.

Each row's `geometry` is a list of {"lat", "lon"} points, the shape Overpass
sends with `out geom`, so /prow-ways can answer in the same format.

Usage (from backend/, with the dev Postgres running):

    scripts/.venv-osm/bin/python scripts/build_osm_ways_dump.py \\
        great-britain-latest.osm.pbf osm_ways.dump

Needs its own venv (scripts/.venv-osm: pip install osmium psycopg) so the
server's requirements stay unchanged. See docs/overpass_option_b_design.md.
"""

import argparse
import json
import os
import resource
import subprocess
import sys
import time

import osmium
import psycopg

# Keep in step with the Overpass query in app/services/overpass_service.py.
DESIGNATIONS = frozenset(
    {
        "public_footpath",
        "public_bridleway",
        "byway_open_to_all_traffic",
        "restricted_byway",
        "public_cycleway",
    }
)
HIGHWAY_TYPES = frozenset({"footway", "footpath", "bridleway", "cycleway"})

DEFAULT_DSN = "postgresql://morow:morow_test_local@localhost:5433/morow_dev"
TABLE = "osm_ways_new"


def wanted(tags) -> bool:
    """True if the Overpass query would return a way with these tags."""
    return (
        tags.get("designation") in DESIGNATIONS
        or "prow_ref" in tags
        or tags.get("highway") in HIGHWAY_TYPES
    )


def way_row(way):
    """(id, tags json, geometry json, min_lon, min_lat, max_lon, max_lat), or None.

    None when a node's location is missing (a way crossing the extract's
    edge); Overpass would return it, but we have no point to draw.
    """
    points = []
    for node in way.nodes:
        loc = node.location
        if not loc.valid():
            return None
        # Overpass gives 7 decimal places; so does OSM itself.
        points.append({"lat": round(loc.lat, 7), "lon": round(loc.lon, 7)})
    if len(points) < 2:
        return None
    lats = [p["lat"] for p in points]
    lons = [p["lon"] for p in points]
    tags = {t.k: t.v for t in way.tags}
    return (
        way.id,
        json.dumps(tags, ensure_ascii=False, separators=(",", ":")),
        json.dumps(points, separators=(",", ":")),
        min(lons),
        min(lats),
        max(lons),
        max(lats),
    )


def extract_date(pbf_path: str) -> str:
    header = osmium.io.Reader(pbf_path, osmium.osm.osm_entity_bits.NOTHING).header()
    return header.get("osmosis_replication_timestamp", "unknown")


def load(pbf_path: str, dsn: str, extract: str) -> dict:
    counts = {"kept": 0, "skipped_no_location": 0}
    with psycopg.connect(dsn, autocommit=True) as conn:
        conn.execute(f"DROP TABLE IF EXISTS {TABLE}")
        # Same layout as migration 0005; the index is built after the load.
        conn.execute(f"""
            CREATE TABLE {TABLE} (
                osm_way_id  bigint            PRIMARY KEY,
                tags        jsonb             NOT NULL,
                geometry    jsonb             NOT NULL,
                min_lon     double precision  NOT NULL,
                min_lat     double precision  NOT NULL,
                max_lon     double precision  NOT NULL,
                max_lat     double precision  NOT NULL
            )
        """)
        with conn.cursor() as cur:
            copy_sql = (
                f"COPY {TABLE} (osm_way_id, tags, geometry, "
                "min_lon, min_lat, max_lon, max_lat) FROM STDIN"
            )
            with cur.copy(copy_sql) as copy:
                processor = (
                    osmium.FileProcessor(pbf_path, osmium.osm.NODE | osmium.osm.WAY)
                    .with_locations("flex_mem")
                    # Locations are stored before filters run, so nodes
                    # never reach Python: only ways with one of these keys.
                    .with_filter(osmium.filter.EntityFilter(osmium.osm.WAY))
                    .with_filter(
                        osmium.filter.KeyFilter("designation", "prow_ref", "highway")
                    )
                )
                for obj in processor:
                    if not wanted(obj.tags):
                        continue
                    row = way_row(obj)
                    if row is None:
                        counts["skipped_no_location"] += 1
                        continue
                    copy.write_row(row)
                    counts["kept"] += 1
        conn.execute(f"""
            CREATE INDEX {TABLE}_box ON {TABLE}
            USING gist (box(point(min_lon, min_lat), point(max_lon, max_lat)))
        """)
        conn.execute(f"ANALYZE {TABLE}")
        # The extract's date travels inside the dump as the table's comment,
        # so the server's refresh script can record it (and keep it on swap).
        conn.execute(f"COMMENT ON TABLE {TABLE} IS 'extract_date={extract}'")
        counts["table_mb"] = round(
            conn.execute(f"SELECT pg_total_relation_size('{TABLE}')").fetchone()[0]
            / 1048576
        )
    return counts


def dump(dsn: str, out_path: str) -> None:
    """pg_dump of the one table, run inside the dev container."""
    with open(out_path, "wb") as out:
        subprocess.run(
            [
                "docker", "exec", "morow-postgres-dev",
                "pg_dump", "-U", "morow", "-d", "morow_dev",
                "-Fc", "-t", TABLE,
            ],
            stdout=out,
            check=True,
        )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("pbf", help="Geofabrik .osm.pbf extract")
    parser.add_argument("dump", help="output pg_dump -Fc file")
    parser.add_argument("--dsn", default=os.environ.get("OSM_WAYS_DSN", DEFAULT_DSN))
    args = parser.parse_args()

    started = time.monotonic()
    extract = extract_date(args.pbf)
    print(f"extract date: {extract}", flush=True)
    counts = load(args.pbf, args.dsn, extract)
    loaded = time.monotonic()
    dump(args.dsn, args.dump)
    done = time.monotonic()

    peak_mb = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss // 1024
    print(f"ways kept: {counts['kept']:,}")
    print(f"skipped (node outside extract): {counts['skipped_no_location']:,}")
    print(f"table with indexes: {counts['table_mb']:,} MB")
    print(f"dump: {os.path.getsize(args.dump) // 1048576:,} MB")
    print(f"filter + load + index: {loaded - started:.0f} s; dump: {done - loaded:.0f} s")
    print(f"peak memory (this process): {peak_mb:,} MB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
