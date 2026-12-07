# MOROW backend — deployment guide

This guide takes you from a blank Mythic Beasts VPS to a running MOROW API
with HTTPS in about 30 minutes.

## Before you start

Have the following ready:

| What | Where to get it |
|---|---|
| Mythic Beasts account | mythic-beasts.com (already registered) |
| VPS provisioned | Mythic Beasts control panel → Servers |
| OSM OAuth2 client ID + secret | openstreetmap.org/oauth2/applications |

---

## Step 1 — Provision the VPS

In the Mythic Beasts control panel:

1. Go to **Servers → Virtual Machines → Order**
2. Image: **Debian 12**
3. Choose a VM size (~£5/month is sufficient for Phase 2.5 testing)
4. Add your SSH public key
5. Click **Order**

Note the public IP address — you'll need it for the DNS A record and SSH.

---

## Step 2 — Add DNS A record

In Mythic Beasts DNS panel for `2e0fru.uk`:

1. Add an **A record**: hostname `morow`, data `<VPS IP>`
2. TTL: 300 (5 minutes)

The domain will be `morow.2e0fru.uk`.

---

## Step 3 — Register the OSM OAuth2 application

1. Go to openstreetmap.org → Settings → OAuth 2 applications → Register new
2. Name: `MOROW`
3. Redirect URIs: `https://morow.2e0fru.uk/api/v1/auth/callback`
4. Permissions: `read user information`
5. Save — copy the **client ID** and **client secret**

---

## Step 4 — Run the setup script on the VPS

SSH into the VPS as root, then run:

```bash
ssh root@morow.2e0fru.uk

# Download and run the setup script:
curl -fsSL https://raw.githubusercontent.com/chrisdebian/morow/main/backend/deploy/server-setup.sh | bash
```

The script will prompt for your OSM credentials and admin email (for Let's Encrypt),
then do everything else automatically:

- Install PostgreSQL, Python, nginx, certbot
- Create the `morow` system user and database
- Clone the repo to `/opt/morow`
- Write `/opt/morow/backend/.env` with generated secrets
- Run Alembic migrations
- Start the FastAPI service via systemd
- Configure nginx and obtain a Let's Encrypt TLS certificate

---

## Step 5 — Verify the deployment

```bash
curl https://morow.2e0fru.uk/health
# Expected: {"status":"ok"}

curl https://morow.2e0fru.uk/docs
# FastAPI auto-generated OpenAPI docs
```

---

## Step 6 — Build the release APK

On your local machine:

```bash
cd /home/chris/dev/MOROW
flutter clean
flutter build apk --release \
    --dart-define=MOROW_API_BASE_URL=https://morow.2e0fru.uk
```

The APK is at `build/app/outputs/flutter-apk/app-release.apk`.

---

## Deploying updates

After merging new backend code, SSH in and run:

```bash
sudo -u morow bash /opt/morow/backend/deploy/deploy.sh
```

Or as root:

```bash
bash /opt/morow/backend/deploy/deploy.sh
```

---

## Useful commands on the server

```bash
# Live service logs
journalctl -u morow-backend -f

# Restart the API
systemctl restart morow-backend

# Check nginx config
nginx -t

# Renew TLS certificate (certbot does this automatically, but test with):
certbot renew --dry-run

# Connect to the database
sudo -u postgres psql morow
```

---

## Security notes

- The `.env` file at `/opt/morow/backend/.env` contains secrets — it is
  `chmod 600` and owned by the `morow` user; it is never committed to git.
- PostgreSQL only listens on localhost.
- uvicorn only listens on `127.0.0.1:8000`; all external traffic goes through nginx.
- The `morow` system user has no login shell and cannot run `sudo`.
- Mythic Beasts is a UK-based processor subject to UK GDPR directly.
