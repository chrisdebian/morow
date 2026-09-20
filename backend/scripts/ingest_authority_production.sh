#!/usr/bin/env bash
# MOROW backend — narrowly-scoped production ingest wrapper.
#
# Deliberately does exactly one thing: run ingest_rowmaps.py --write-to-db for a single
# authority against the production database. Nothing else — no arbitrary command execution.
# This is the sole entry point a remote automation permission should ever be scoped to; it must
# never grow additional capabilities without a fresh review of that scoping.
#
# Usage: ingest_authority_production.sh <AUTHORITY_CODE> <"Council Name">
# Example: ingest_authority_production.sh BD "Barking and Dagenham"

set -euo pipefail

if [ "$#" -ne 2 ]; then
    echo "Usage: $0 <AUTHORITY_CODE> <\"Council Name\">" >&2
    exit 1
fi

AUTHORITY_CODE="$1"
COUNCIL="$2"

if ! [[ "${AUTHORITY_CODE}" =~ ^[A-Z0-9]{2}$ ]]; then
    echo "AUTHORITY_CODE must be exactly 2 uppercase letters/digits, got: ${AUTHORITY_CODE}" >&2
    exit 1
fi

REPO_DIR="/opt/morow"
BACKEND_DIR="${REPO_DIR}/backend"
VENV="${BACKEND_DIR}/.venv"

(
    set -a
    # shellcheck source=/dev/null
    source "${BACKEND_DIR}/.env"
    set +a
    cd "${BACKEND_DIR}"
    "${VENV}/bin/python" scripts/ingest_rowmaps.py \
        --authority-code "${AUTHORITY_CODE}" \
        --council "${COUNCIL}" \
        --write-to-db
)

echo "[MOROW] Ingested ${COUNCIL} (${AUTHORITY_CODE}) into production."
