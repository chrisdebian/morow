"""Add a mandatory licence column to council_ways.

Every council_ways row already carries a free-text attribution string, but
nothing recorded which licence a council's data is actually under as
structured data — attribution text and licence identifier answer different
questions (attribution is often mandated verbatim by the council, e.g.
Shropshire's "Contains OS data (c) Crown Copyright 2026"; the licence is
what actually permits use in the first place). This project's whole premise
is open-council-data-only, so that constraint needs to be enforced by the
schema, not just remembered — see the PRoW Open Data roadmap and
council-open-data-tracker.md for the source-of-truth licence status per
council.

Revision ID: 0003
Revises: 0002
Create Date: 2026-07-23
"""

from typing import Sequence, Union
from alembic import op

revision: str = "0003"
down_revision: Union[str, None] = "0002"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.execute("ALTER TABLE council_ways ADD COLUMN licence text")

    # Backfill existing rows before enforcing NOT NULL. Wiltshire is the
    # only council ingested as of this migration; both councils ingested so
    # far are OGL — see council-open-data-tracker.md for the confirmation
    # trail (Wiltshire: direct OGL v3 statement; Shropshire: OGL via a
    # derived-data exemption, Julie Edwards, 2026-07-14).
    op.execute(
        "UPDATE council_ways SET licence = 'OGL-3.0' WHERE council = 'Wiltshire'"
    )

    op.execute(
        "ALTER TABLE council_ways ALTER COLUMN licence SET NOT NULL"
    )
    op.execute(
        "ALTER TABLE council_ways ADD CONSTRAINT council_ways_licence_not_blank "
        "CHECK (licence <> '')"
    )


def downgrade() -> None:
    op.execute("ALTER TABLE council_ways DROP CONSTRAINT council_ways_licence_not_blank")
    op.execute("ALTER TABLE council_ways DROP COLUMN licence")
