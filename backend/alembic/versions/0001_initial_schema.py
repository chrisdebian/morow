"""Initial schema — users, ways, walks, walk_ways, points_events

Revision ID: 0001
Revises:
Create Date: 2026-06-07
"""

from typing import Sequence, Union
from alembic import op
import sqlalchemy as sa

revision: str = "0001"
down_revision: Union[str, None] = None
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.execute("""
        CREATE TABLE users (
            osm_user_id         bigint          PRIMARY KEY,
            display_name        text            NOT NULL,
            joined_at           timestamptz     NOT NULL DEFAULT now(),
            consent_at          timestamptz,
            consent_version     integer,
            anonymised_at       timestamptz,
            default_activity    text            NOT NULL DEFAULT 'walking'
                                CHECK (default_activity IN
                                    ('walking', 'cycling', 'horse_riding', 'driving'))
        )
    """)

    op.execute("""
        CREATE TABLE ways (
            osm_way_id          bigint          PRIMARY KEY,
            designation         text            NOT NULL,
            walk_count          integer         NOT NULL DEFAULT 0,
            last_walked_at      timestamptz,
            first_walked_at     timestamptz,
            first_walked_by     bigint          REFERENCES users (osm_user_id)
                                ON DELETE SET NULL
        )
    """)

    op.execute("""
        CREATE TABLE walks (
            walk_id             uuid            PRIMARY KEY,
            user_id             bigint          NOT NULL
                                REFERENCES users (osm_user_id) ON DELETE CASCADE,
            activity            text            NOT NULL
                                CHECK (activity IN
                                    ('walking', 'cycling', 'horse_riding', 'driving')),
            started_at          timestamptz     NOT NULL,
            ended_at            timestamptz     NOT NULL,
            distance_m          integer         NOT NULL CHECK (distance_m >= 0),
            osm_trace_id        bigint
        )
    """)

    op.execute("""
        CREATE TABLE walk_ways (
            walk_id             uuid            NOT NULL
                                REFERENCES walks (walk_id) ON DELETE CASCADE,
            osm_way_id          bigint          NOT NULL
                                REFERENCES ways (osm_way_id),
            distance_m          integer         NOT NULL CHECK (distance_m >= 0),
            PRIMARY KEY (walk_id, osm_way_id)
        )
    """)

    op.execute("""
        CREATE TABLE points_events (
            id                  bigserial       PRIMARY KEY,
            user_id             bigint          NOT NULL
                                REFERENCES users (osm_user_id) ON DELETE CASCADE,
            walk_id             uuid            NOT NULL
                                REFERENCES walks (walk_id) ON DELETE CASCADE,
            osm_way_id          bigint          NOT NULL
                                REFERENCES ways (osm_way_id),
            points              integer         NOT NULL CHECK (points > 0),
            reason              text            NOT NULL
                                CHECK (reason IN
                                    ('distance', 'first_morow_walk', 'rare_path',
                                     'condition_report')),
            earned_at           timestamptz     NOT NULL DEFAULT now()
        )
    """)

    # Index to speed up the leaderboard query (SUM points GROUP BY user_id)
    op.execute("CREATE INDEX idx_points_events_user_id ON points_events (user_id)")
    # Index for per-walk points lookup
    op.execute("CREATE INDEX idx_points_events_walk_id ON points_events (walk_id)")
    # Index for rarity queries (walk_count on ways)
    op.execute("CREATE INDEX idx_ways_walk_count ON ways (walk_count)")


def downgrade() -> None:
    op.execute("DROP TABLE IF EXISTS points_events CASCADE")
    op.execute("DROP TABLE IF EXISTS walk_ways CASCADE")
    op.execute("DROP TABLE IF EXISTS walks CASCADE")
    op.execute("DROP TABLE IF EXISTS ways CASCADE")
    op.execute("DROP TABLE IF EXISTS users CASCADE")
