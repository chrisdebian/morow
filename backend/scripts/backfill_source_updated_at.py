"""One-off backfill: populate council_ways.source_updated_at for every row
already written by ingest_rowmaps.py before it started setting that column
(2026-09-21).

No re-fetch from Rowmaps needed - every row already carries its authority's
full attribution text, which already embeds the "date of this data is ..."
sentence parse_source_updated_at() extracts. This just derives a value from
data already sitting in the table.

Read-only against Rowmaps, but writes to production council_ways - review
the dry-run output (the default) before passing --write-to-db.

Run manually:
    python -m scripts.backfill_source_updated_at
    python -m scripts.backfill_source_updated_at --write-to-db
"""

import argparse
import asyncio
import sys
from pathlib import Path

import asyncpg

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from app.config import get_settings
from scripts.ingest_rowmaps import date_to_utc_midnight, parse_source_updated_at


async def backfill(write_to_db: bool) -> None:
    settings = get_settings()
    pool = await asyncpg.create_pool(settings.database_url)

    async with pool.acquire() as conn:
        # One representative attribution string per council is enough - every
        # row for a given council carries byte-identical attribution text
        # (see ingest_rowmaps.py's extract_attribution()).
        rows = await conn.fetch(
            """
            SELECT DISTINCT ON (council) council, attribution
            FROM council_ways
            WHERE source_updated_at IS NULL AND attribution IS NOT NULL
            ORDER BY council
            """
        )

        resolved = 0
        unresolved: list[str] = []
        for row in rows:
            source_updated_at = parse_source_updated_at(row["attribution"])
            if source_updated_at is None:
                unresolved.append(row["council"])
                continue

            resolved += 1
            print(f"{row['council']}: {source_updated_at}")

            if write_to_db:
                await conn.execute(
                    """
                    UPDATE council_ways
                    SET source_updated_at = $1
                    WHERE council = $2 AND source_updated_at IS NULL
                    """,
                    date_to_utc_midnight(source_updated_at),
                    row["council"],
                )

        print(f"\n{resolved} councils resolved, {len(unresolved)} unresolved.")
        if unresolved:
            print(f"Unresolved (no parseable date in attribution): {unresolved}")

        if not write_to_db:
            print("\nDry run only (--write-to-db not passed) - nothing written.")

    await pool.close()


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--write-to-db",
        action="store_true",
        help="Actually write source_updated_at. Without this, reports only.",
    )
    args = parser.parse_args()
    asyncio.run(backfill(args.write_to_db))


if __name__ == "__main__":
    main()
