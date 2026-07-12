"""Council-sourced PRoW ways — vertical slice for the council data
augmentation layer, starting with Wiltshire only.

Revision ID: 0002
Revises: 0001
Create Date: 2026-07-12
"""

from typing import Sequence, Union
from alembic import op
import sqlalchemy as sa

revision: str = "0002"
down_revision: Union[str, None] = "0001"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.execute("""
        CREATE TABLE council_ways (
            id                   bigserial       PRIMARY KEY,
            council              text            NOT NULL,
            -- Source's own stable per-feature identifier (e.g. ArcGIS
            -- OBJECTID), NOT prow_ref — a single prow_ref can legitimately
            -- cover multiple physical segments with different designations
            -- (confirmed for real: Wiltshire's CHIP116 is both a 222m
            -- footpath and a separate 61m bridleway segment under the same
            -- reference). Deduplicating on prow_ref alone silently drops
            -- real segments.
            source_id            text            NOT NULL,
            prow_ref             text,
            designation          text            NOT NULL
                                 CHECK (designation IN
                                     ('public_footpath', 'public_bridleway',
                                      'restricted_byway',
                                      'byway_open_to_all_traffic')),
            -- Geometry as a JSON array of [lon, lat] pairs, not a PostGIS
            -- geometry column — no PostGIS extension in use on this
            -- database. Bounding box columns below give cheap viewport
            -- filtering without needing spatial indexing.
            geometry_json        jsonb           NOT NULL,
            bbox_min_lon         double precision NOT NULL,
            bbox_min_lat         double precision NOT NULL,
            bbox_max_lon         double precision NOT NULL,
            bbox_max_lat         double precision NOT NULL,
            source_updated_at    timestamptz,
            attribution          text            NOT NULL,
            ingested_at          timestamptz     NOT NULL DEFAULT now(),
            UNIQUE (council, source_id)
        )
    """)

    # Bbox columns are queried with simple range comparisons (viewport
    # rectangle overlap) — a plain btree index on each bound is sufficient
    # at this scale (single-council slice); revisit if/when this covers
    # enough councils that a proper spatial index becomes worthwhile.
    op.execute(
        "CREATE INDEX idx_council_ways_bbox "
        "ON council_ways (bbox_min_lon, bbox_max_lon, bbox_min_lat, bbox_max_lat)"
    )


def downgrade() -> None:
    op.execute("DROP TABLE IF EXISTS council_ways CASCADE")
