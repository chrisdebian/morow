#!/usr/bin/env bash
# MOROW backend — deploy / update script.
# Run on the server as the morow user (or root).
# Safe to run repeatedly; pulls latest code and restarts.

set -euo pipefail

REPO_DIR="/opt/morow"
BACKEND_DIR="${REPO_DIR}/backend"
VENV="${BACKEND_DIR}/.venv"

echo "[MOROW] Pulling latest code..."
git -C "${REPO_DIR}" pull --ff-only

echo "[MOROW] Installing/updating Python dependencies..."
"${VENV}/bin/pip" install -q -r "${BACKEND_DIR}/requirements.txt"

echo "[MOROW] Running database migrations..."
(
    set -a
    # shellcheck source=/dev/null
    source "${BACKEND_DIR}/.env"
    set +a
    cd "${BACKEND_DIR}"
    "${VENV}/bin/alembic" upgrade head
)

echo "[MOROW] Restarting service..."
systemctl restart morow-backend

# The workers take a few seconds to start, so keep asking for up to 30 seconds
# before calling it a failure.
HEALTH_URL="http://127.0.0.1:8000/health"
HEALTH_TIMEOUT=30

echo "[MOROW] Waiting for the health check (up to ${HEALTH_TIMEOUT} seconds)..."
deadline=$((SECONDS + HEALTH_TIMEOUT))
until curl -sf --max-time 5 "${HEALTH_URL}" | grep -q '"ok"'; do
    if (( SECONDS >= deadline )); then
        echo "[MOROW] WARNING: no healthy answer within ${HEALTH_TIMEOUT} seconds of the restart."
        echo "        Check logs: journalctl -u morow-backend -n 50"
        exit 1
    fi
    sleep 1
done
echo "[MOROW] Deployed successfully. Health check: OK"
