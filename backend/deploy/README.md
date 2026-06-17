# MOROW backend — deployment guide

This guide takes you from a blank Hetzner VPS to a running MOROW API
with HTTPS in about 30 minutes.

## Before you start

Have the following ready:

| What | Where to get it |
|---|---|
| Hetzner account | hetzner.com |
| Hetzner DPA signed | Hetzner console → Account → Legal documents |
| DuckDNS account + subdomain | duckdns.org (sign in with GitHub) |
| DuckDNS token | duckdns.org dashboard (one token per account) |
| OSM OAuth2 client ID + secret | openstreetmap.org/oauth2/applications |

---

## Step 1 — Provision the VPS

In the Hetzner console:

1. **New server**
2. Location: Falkenstein (Germany) or Helsinki (Finland)
3. Image: **Debian 12**
4. Type: **CAX11** (ARM, 2 vCPU, 4 GB RAM, 40 GB — ~£4/month)
5. SSH key: add your public key
6. Click **Create & Buy**

Note the public IP address — you'll need it in the next step.

---

## Step 2 — Point DuckDNS at the VPS

1. Go to duckdns.org and log in
2. Create the subdomain `morow` (or your chosen name)
3. Enter the VPS IP address and click **update ip**
4. Copy your token — it's on the same page

The domain will be `morow.duckdns.org` (or whatever you chose).

---

## Step 3 — Register the OSM OAuth2 application

1. Go to openstreetmap.org → Settings → OAuth 2 applications → Register new
2. Name: `MOROW`
3. Redirect URIs: `https://morow.duckdns.org/api/v1/auth/callback`
4. Permissions: `read user information`
5. Save — copy the **client ID** and **client secret**

---

## Step 4 — Run the setup script on the VPS

SSH into the VPS as root, then run:

```bash
ssh root@morow.duckdns.org

# Download and run the setup script:
curl -fsSL https://codeberg.org/morow/morow/raw/branch/main/backend/deploy/server-setup.sh | bash
```

The script will prompt for your DuckDNS token, OSM credentials, and admin
email (for Let's Encrypt), then do everything else automatically:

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
curl https://morow.duckdns.org/health
# Expected: {"status":"ok"}

curl https://morow.duckdns.org/docs
# FastAPI auto-generated OpenAPI docs
```

---

## Step 6 — Build the release APK

On your local machine:

```bash
cd /home/chris/dev/MOROW
flutter clean
flutter build apk --release \
    --dart-define=MOROW_API_BASE_URL=https://morow.duckdns.org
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
- Hetzner DPA must be signed before any real user data is processed —
  see Hetzner console → Account → Legal documents.
