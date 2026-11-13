"""Our own copy of the paths the map shows (Overpass option B, step 1).

Public Overpass servers are often overloaded, and a cache can't answer for a
place nobody has asked about before. This table will hold the Great Britain
paths the app asks for today (the five designation values, prow_ref, and
highway = footway, footpath, bridleway or cycleway), filled monthly from an
extract. See docs/overpass_option_b_design.md.

This step only creates the empty table and its index; nothing reads it yet,
so it changes nothing for users.

The box columns hold the bounding box of each way. The GiST index on
box(point(min_lon, min_lat), point(max_lon, max_lat)) answered a
Corsham-sized box in 10 ms in the 2026-11-04 measurement, against 1.1 s with
a plain index. PostGIS is not needed.

The table can be rebuilt from the extract, so backups may leave it out.

Revision ID: 0005
Revises: 0004
Create Date: 2026-11-13
"""

from typing import Sequence, Union
from alembic import op

revision: str = "0005"
down_revision: Union[str, None] = "0004"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.execute("""
        CREATE TABLE osm_ways (
            osm_way_id  bigint            PRIMARY KEY,
            tags        jsonb             NOT NULL,
            geometry    jsonb             NOT NULL,
            min_lon     double precision  NOT NULL,
            min_lat     double precision  NOT NULL,
            max_lon     double precision  NOT NULL,
            max_lat     double precision  NOT NULL
        )
    """)
    op.execute("""
        CREATE INDEX osm_ways_box ON osm_ways
        USING gist (box(point(min_lon, min_lat), point(max_lon, max_lat)))
    """)


def downgrade() -> None:
    op.execute("DROP TABLE osm_ways")
