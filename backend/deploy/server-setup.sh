#!/usr/bin/env bash
# MOROW backend — one-time server bootstrap.
# Run as root on a fresh Debian 12 (Bookworm) VPS.
# Tested on Hetzner CAX11 (ARM, aarch64).
#
# Usage:
#   wget -qO- https://codeberg.org/morow/morow/raw/branch/main/backend/deploy/server-setup.sh | bash
#   — or copy the file and run: bash server-setup.sh
#
# What it does:
#   1. Installs PostgreSQL 16, Python 3.12, nginx, certbot, git
#   2. Creates a 'morow' system user
#   3. Creates the PostgreSQL database and user
#   4. Clones the repo to /opt/morow
#   5. Creates a Python venv and installs requirements
#   6. Writes /opt/morow/backend/.env from your answers
#   7. Runs Alembic migrations
#   8. Installs and enables the systemd service
#   9. Installs and enables the nginx config
#  10. Sets up a DuckDNS IP-update cron job
#  11. Runs certbot to obtain a Let's Encrypt TLS certificate

set -euo pipefail

# ── Colour helpers ────────────────────────────────────────────────────────────
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()  { echo -e "${GREEN}[MOROW]${NC} $*"; }
warn()  { echo -e "${YELLOW}[WARN] ${NC} $*"; }
abort() { echo -e "${RED}[ABORT]${NC} $*"; exit 1; }

[[ "$(id -u)" -eq 0 ]] || abort "Run this script as root."

# ── Prompts ───────────────────────────────────────────────────────────────────
echo
echo "═══════════════════════════════════════════════"
echo "  MOROW backend — server setup"
echo "═══════════════════════════════════════════════"
echo
echo "You will be asked for a few values. Have ready:"
echo "  • Your DuckDNS token (from duckdns.org)"
echo "  • Your OSM OAuth2 client ID and secret"
echo "    (from openstreetmap.org/oauth2/applications)"
echo

read -rp "DuckDNS subdomain (e.g. morow → morow.duckdns.org): " DUCKDNS_SUBDOMAIN
read -rp "DuckDNS token: " DUCKDNS_TOKEN
read -rp "OSM OAuth2 client ID: " OSM_CLIENT_ID
read -rp "OSM OAuth2 client secret: " OSM_CLIENT_SECRET
read -rp "Admin email (for Let's Encrypt): " ADMIN_EMAIL

DOMAIN="${DUCKDNS_SUBDOMAIN}.duckdns.org"
DB_PASS="$(python3 -c 'import secrets; print(secrets.token_urlsafe(24))')"
JWT_SECRET="$(python3 -c 'import secrets; print(secrets.token_hex(32))')"

info "Domain will be: ${DOMAIN}"
echo

# ── System packages ───────────────────────────────────────────────────────────
info "Updating package lists..."
apt-get update -qq

info "Installing packages (PostgreSQL, Python, nginx, certbot, git)..."
apt-get install -y -qq \
    postgresql \
    python3.12 python3.12-venv python3.12-dev \
    nginx \
    certbot python3-certbot-nginx \
    git \
    curl

# ── System user ───────────────────────────────────────────────────────────────
if ! id morow &>/dev/null; then
    info "Creating 'morow' system user..."
    useradd --system --shell /usr/sbin/nologin --home-dir /opt/morow --create-home morow
else
    info "'morow' user already exists."
fi

# ── PostgreSQL ────────────────────────────────────────────────────────────────
info "Configuring PostgreSQL..."
systemctl enable --quiet postgresql
systemctl start postgresql

sudo -u postgres psql -tc "SELECT 1 FROM pg_roles WHERE rolname='morow'" \
    | grep -q 1 || \
    sudo -u postgres psql -c "CREATE USER morow WITH PASSWORD '${DB_PASS}';"

sudo -u postgres psql -tc "SELECT 1 FROM pg_database WHERE datname='morow'" \
    | grep -q 1 || \
    sudo -u postgres psql -c "CREATE DATABASE morow OWNER morow;"

DATABASE_URL="postgresql://morow:${DB_PASS}@localhost:5432/morow"

# ── Clone repo ────────────────────────────────────────────────────────────────
REPO_DIR="/opt/morow"
if [[ ! -d "${REPO_DIR}/.git" ]]; then
    info "Cloning MOROW repository to ${REPO_DIR}..."
    git clone "https://codeberg.org/morow/morow.git" "${REPO_DIR}"
    chown -R morow:morow "${REPO_DIR}"
else
    info "Repository already present at ${REPO_DIR}."
fi

# ── Python venv ───────────────────────────────────────────────────────────────
BACKEND_DIR="${REPO_DIR}/backend"
VENV_DIR="${BACKEND_DIR}/.venv"

info "Creating Python virtual environment..."
sudo -u morow python3.12 -m venv "${VENV_DIR}"

info "Installing Python dependencies..."
sudo -u morow "${VENV_DIR}/bin/pip" install -q -r "${BACKEND_DIR}/requirements.txt"

# ── .env file ─────────────────────────────────────────────────────────────────
ENV_FILE="${BACKEND_DIR}/.env"
info "Writing ${ENV_FILE}..."
cat > "${ENV_FILE}" <<EOF
DATABASE_URL=${DATABASE_URL}
OSM_CLIENT_ID=${OSM_CLIENT_ID}
OSM_CLIENT_SECRET=${OSM_CLIENT_SECRET}
JWT_SECRET=${JWT_SECRET}
JWT_ALGORITHM=HS256
JWT_EXPIRE_MINUTES=43200
PRIVACY_NOTICE_VERSION=1
EOF
chown morow:morow "${ENV_FILE}"
chmod 600 "${ENV_FILE}"

# ── Alembic migrations ────────────────────────────────────────────────────────
info "Running database migrations..."
sudo -u morow bash -c "
    set -a; source '${ENV_FILE}'; set +a
    cd '${BACKEND_DIR}'
    '${VENV_DIR}/bin/alembic' upgrade head
"

# ── systemd service ───────────────────────────────────────────────────────────
info "Installing systemd service..."
cp "${BACKEND_DIR}/deploy/morow-backend.service" /etc/systemd/system/morow-backend.service
systemctl daemon-reload
systemctl enable --quiet morow-backend
systemctl start morow-backend

# Give it a moment to start, then check the health endpoint.
sleep 2
if curl -sf http://127.0.0.1:8000/health | grep -q '"ok"'; then
    info "Backend is up: http://127.0.0.1:8000/health ✓"
else
    warn "Backend health check failed — check: journalctl -u morow-backend -n 50"
fi

# ── nginx ─────────────────────────────────────────────────────────────────────
info "Configuring nginx..."

# Substitute the domain into the nginx template.
sed "s/MOROW_DOMAIN/${DOMAIN}/g" \
    "${BACKEND_DIR}/deploy/morow-api.nginx.conf" \
    > /etc/nginx/sites-available/morow-api

ln -sf /etc/nginx/sites-available/morow-api /etc/nginx/sites-enabled/morow-api
rm -f /etc/nginx/sites-enabled/default

nginx -t && systemctl reload nginx

# ── DuckDNS cron ─────────────────────────────────────────────────────────────
info "Setting up DuckDNS IP-update cron job (every 5 minutes)..."
DUCKDNS_SCRIPT="/opt/morow/duckdns-update.sh"
cat > "${DUCKDNS_SCRIPT}" <<EOF
#!/usr/bin/env bash
curl -sf "https://www.duckdns.org/update?domains=${DUCKDNS_SUBDOMAIN}&token=${DUCKDNS_TOKEN}&ip=" \
    -o /var/log/duckdns.log
EOF
chmod 700 "${DUCKDNS_SCRIPT}"
chown morow:morow "${DUCKDNS_SCRIPT}"

# Run once immediately to set the IP before certbot needs the domain.
bash "${DUCKDNS_SCRIPT}"
info "DuckDNS updated — current IP registered."

# Add to root crontab (runs as morow).
(crontab -l 2>/dev/null || true; \
 echo "*/5 * * * * morow /opt/morow/duckdns-update.sh") \
    | crontab -

# ── Let's Encrypt ─────────────────────────────────────────────────────────────
info "Obtaining Let's Encrypt TLS certificate for ${DOMAIN}..."
info "(Waiting 10 s for DNS propagation...)"
sleep 10

certbot --nginx \
    -d "${DOMAIN}" \
    --email "${ADMIN_EMAIL}" \
    --agree-tos \
    --non-interactive \
    --redirect

systemctl reload nginx

# ── Summary ───────────────────────────────────────────────────────────────────
echo
echo "═══════════════════════════════════════════════"
echo "  MOROW backend setup complete"
echo "═══════════════════════════════════════════════"
echo
echo "  API base URL : https://${DOMAIN}"
echo "  Health check : https://${DOMAIN}/health"
echo
echo "  Secrets are stored in: ${ENV_FILE}"
echo "  Keep this file safe — it is not in git."
echo
echo "  Service logs : journalctl -u morow-backend -f"
echo "  Deploy updates: bash ${BACKEND_DIR}/deploy/deploy.sh"
echo
echo "Next steps:"
echo "  1. Update the OSM OAuth2 redirect URI at"
echo "     openstreetmap.org/oauth2/applications"
echo "     to: https://${DOMAIN}/api/v1/auth/callback"
echo "  2. Build a release APK with:"
echo "     flutter build apk --release \\"
echo "       --dart-define=MOROW_API_BASE_URL=https://${DOMAIN}"
echo
