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

sleep 2
if curl -sf http://127.0.0.1:8000/health | grep -q '"ok"'; then
    echo "[MOROW] Deployed successfully. Health check: OK"
else
    echo "[MOROW] WARNING: health check failed after restart."
    echo "        Check logs: journalctl -u morow-backend -n 50"
    exit 1
fi
