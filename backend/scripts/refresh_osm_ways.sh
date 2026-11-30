#!/usr/bin/env bash
# MOROW backend: refresh the osm_ways table from an uploaded dump
# (Overpass option B, step 4; see docs/overpass_option_b_design.md, "Refreshing").
#
# Run on the server as the morow user, in the daytime, after uploading a dump
# built on the UM700 by scripts/build_osm_ways_dump.py. The 1 GB server does
# no filtering: it only loads the dump into a side table and swaps it in.
#
#   1. Refuse to start with too little free disk, or an unreadable dump.
#   2. Load the dump into osm_ways_new (index built by pg_restore), ANALYZE.
#   3. Refuse to swap if the new table has under 90% of the current rows.
#   4. In one transaction: rename the new table (and its indexes) into place
#      and drop the old one, so users see no gap.
#   5. Delete the dump and print the extract's date (kept as the table's
#      comment) and the figures step 5 needs: time, disk and WAL.
#
# If anything fails before the swap, osm_ways_new is dropped and the live
# table carries on serving. The dump is kept so the refresh can be retried.
#
# Usage (from /opt/morow/backend):
#   scripts/refresh_osm_ways.sh [--keep-dump] [--min-free-mb N]
#                               [--disk-path DIR] /path/to/osm_ways.dump
#
# The database address comes from DATABASE_URL (read from .env if not set).
# PSQL and PG_RESTORE may name other commands, e.g. a Docker image for a
# local trial: PSQL="docker run --rm -i --network host postgres:15 psql".

set -euo pipefail

KEEP_DUMP=0
MIN_FREE_MB=3072   # design: refuse to start with under 3 GB free
DISK_PATH=/var/lib/postgresql
MIN_ROW_RATIO_PCT=90
DUMP=""

usage() {
    sed -n '2,/^$/p' "$0" | sed 's/^# \{0,1\}//'
    exit 2
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --keep-dump) KEEP_DUMP=1; shift ;;
        --min-free-mb) MIN_FREE_MB="$2"; shift 2 ;;
        --disk-path) DISK_PATH="$2"; shift 2 ;;
        -h|--help) usage ;;
        -*) echo "[osm_ways] Unknown option: $1" >&2; usage ;;
        *) DUMP="$1"; shift ;;
    esac
done
[[ -n "$DUMP" ]] || usage

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -z "${DATABASE_URL:-}" && -f "${SCRIPT_DIR}/../.env" ]]; then
    set -a
    # shellcheck source=/dev/null
    source "${SCRIPT_DIR}/../.env"
    set +a
fi
: "${DATABASE_URL:?DATABASE_URL is not set}"

read -r -a PSQL_CMD <<< "${PSQL:-psql}"
read -r -a PG_RESTORE_CMD <<< "${PG_RESTORE:-pg_restore}"

log() { echo "[osm_ways] $*"; }
die() { echo "[osm_ways] ERROR: $*" >&2; exit 1; }

sql() {
    "${PSQL_CMD[@]}" "$DATABASE_URL" -X -q -At -v ON_ERROR_STOP=1 \
        -c "SET client_min_messages TO warning" -c "$1"
}

free_mb() {
    local path="$DISK_PATH"
    [[ -d "$path" ]] || path=/
    df -Pm "$path" | awk 'NR == 2 { print $4 }'
}

# --- 1. Checks before starting --------------------------------------------

[[ -r "$DUMP" ]] || die "cannot read dump: $DUMP"

FREE_BEFORE=$(free_mb)
log "free disk: ${FREE_BEFORE} MB (need ${MIN_FREE_MB} MB)"
(( FREE_BEFORE >= MIN_FREE_MB )) || die "too little free disk; nothing changed"

# The dump is read from stdin, so a containerised pg_restore works too.
# A dump from a newer Postgres than this pg_restore fails here.
LISTING=$("${PG_RESTORE_CMD[@]}" --list < "$DUMP") \
    || die "pg_restore cannot read the dump (newer Postgres?); nothing changed"
grep -q "TABLE public osm_ways_new " <<< "$LISTING" \
    || die "the dump holds no osm_ways_new table; nothing changed"

[[ -n "$(sql "SELECT to_regclass('public.osm_ways')")" ]] \
    || die "no osm_ways table: run the migrations (deploy.sh) first"

OLD_ROWS=$(sql "SELECT count(*) FROM osm_ways")
log "current osm_ways: ${OLD_ROWS} ways"

# --- 2. Load into the side table ------------------------------------------

SWAPPED=0
cleanup() {
    local status=$?
    if (( status != 0 && SWAPPED == 0 )); then
        log "failed before the swap: dropping osm_ways_new; osm_ways unchanged"
        sql "DROP TABLE IF EXISTS osm_ways_new" || true
        log "dump kept for a retry: $DUMP"
    fi
}
trap cleanup EXIT

# Leftovers from an earlier failed run.
sql "DROP TABLE IF EXISTS osm_ways_new; DROP TABLE IF EXISTS osm_ways_old"

WAL_START=$(sql "SELECT pg_current_wal_lsn()")
T0=$(date +%s)
log "loading the dump into osm_ways_new..."
"${PG_RESTORE_CMD[@]}" --no-owner --no-privileges --single-transaction \
    --exit-on-error -d "$DATABASE_URL" < "$DUMP"
T1=$(date +%s)
sql "ANALYZE osm_ways_new"
T2=$(date +%s)

# --- 3. Check the result --------------------------------------------------

NEW_ROWS=$(sql "SELECT count(*) FROM osm_ways_new")
log "new table: ${NEW_ROWS} ways"
(( NEW_ROWS > 0 )) || die "the new table is empty; not swapping"
if (( OLD_ROWS > 0 && NEW_ROWS * 100 < OLD_ROWS * MIN_ROW_RATIO_PCT )); then
    die "new table has under ${MIN_ROW_RATIO_PCT}% of the current ${OLD_ROWS} ways; not swapping"
fi
for idx in osm_ways_new_pkey osm_ways_new_box; do
    [[ -n "$(sql "SELECT to_regclass('public.${idx}')")" ]] \
        || die "index ${idx} missing after the load; not swapping"
done

# --- 4. Swap in one transaction -------------------------------------------

log "swapping osm_ways_new into place..."
sql "BEGIN;
ALTER TABLE osm_ways RENAME TO osm_ways_old;
ALTER INDEX osm_ways_pkey RENAME TO osm_ways_old_pkey;
ALTER INDEX osm_ways_box RENAME TO osm_ways_old_box;
ALTER TABLE osm_ways_new RENAME TO osm_ways;
ALTER INDEX osm_ways_new_pkey RENAME TO osm_ways_pkey;
ALTER INDEX osm_ways_new_box RENAME TO osm_ways_box;
DROP TABLE osm_ways_old;
COMMIT;"
SWAPPED=1
T3=$(date +%s)

# --- 5. Tidy up and report ------------------------------------------------

WAL_MB=$(sql "SELECT round(pg_wal_lsn_diff(pg_current_wal_lsn(), '${WAL_START}') / 1048576)")
TABLE_MB=$(sql "SELECT round(pg_total_relation_size('osm_ways') / 1048576)")
EXTRACT=$(sql "SELECT coalesce(obj_description('osm_ways'::regclass, 'pg_class'), '')")
EXTRACT=${EXTRACT#extract_date=}

if (( KEEP_DUMP )); then
    log "dump kept (--keep-dump): $DUMP"
else
    rm -f -- "$DUMP"
    log "dump deleted"
fi

log "done: ${OLD_ROWS} -> ${NEW_ROWS} ways"
log "extract date: ${EXTRACT:-unknown (dump has no extract_date comment)}"
log "load + index: $((T1 - T0)) s; analyze: $((T2 - T1)) s; swap: $((T3 - T2)) s"
log "table with indexes: ${TABLE_MB} MB; WAL written: about ${WAL_MB} MB"
log "free disk: ${FREE_BEFORE} MB before, $(free_mb) MB after"
log "the app's caches pick up the new table within 15 minutes"
