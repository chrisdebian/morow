"""Keep Overpass answers in the database, not just in each worker's memory.

The in-memory cache in services/overpass_service.py was lost on every
restart and not shared between the 2 uvicorn workers, so the stale-answer
fallback added 2026-10-24 rarely had anything to serve. In the 24 hours to
2026-10-26, 34 of 51 /prow-ways requests failed with both public Overpass
servers overloaded. One row per grid cell (see _snap_bbox); the service
caps the row count so this table stays small on a tight disk.

Revision ID: 0004
Revises: 0003
Create Date: 2026-10-26
"""

from typing import Sequence, Union
from alembic import op

revision: str = "0004"
down_revision: Union[str, None] = "0003"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.execute("""
        CREATE TABLE overpass_cache (
            cell        text         PRIMARY KEY,
            fetched_at  timestamptz  NOT NULL DEFAULT now(),
            body        jsonb        NOT NULL
        )
    """)
    op.execute("CREATE INDEX overpass_cache_fetched_at ON overpass_cache (fetched_at)")


def downgrade() -> None:
    op.execute("DROP TABLE overpass_cache")
