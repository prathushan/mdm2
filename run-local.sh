#!/usr/bin/env bash
# SFT MDM - local run helper (admin UI only; no Docker / NanoMDM / SCEP).
# For browsing the admin interface and first-run setup from this or another Mac on the LAN.
# Apple device enrollment needs the full Docker stack + trusted TLS + an Apple push certificate.
set -euo pipefail
cd "$(dirname "$0")"

VENV=".venv-run"
ENVF=".env.local"
PORT="${PORT:-8080}"

[ -d "$VENV" ] || { echo "Run the setup first: python3 -m venv $VENV && pip install -r app/requirements.txt"; exit 1; }
# shellcheck disable=SC1090
source "$VENV/bin/activate"

# LAN address other machines use to reach this server
LAN_IP="$(ipconfig getifaddr en0 2>/dev/null || ipconfig getifaddr en1 2>/dev/null || echo 127.0.0.1)"

# Generate persistent secrets + host once (kept out of git by .gitignore's .env.* rule)
if [ ! -f "$ENVF" ]; then
  rnd() { openssl rand -base64 48 | tr -dc 'A-Za-z0-9' | head -c 48; }
  {
    echo "MDM_PUBLIC_HOST=$LAN_IP"
    echo "NANOMDM_API_KEY=$(rnd)"
    echo "WEBHOOK_HMAC_KEY=$(rnd)"
    echo "SCEP_VERIFY_TOKEN=$(rnd)"
    echo "MDM_SECRET_KEY=$(rnd)"
    echo "MDM_DATA=$(pwd)/data/app"
    echo "MDM_INSECURE_COOKIES=1"   # allow login over plain HTTP on the LAN (test only)
    echo "MDM_OFFLINE=1"            # skip external GeoIP / release-check downloads
    echo "MDM_DISABLE_2FA=1"   # TEST ONLY: skip TOTP 2FA on the LAN
  } > "$ENVF"
  chmod 600 "$ENVF"
  echo "Wrote $ENVF (secrets generated). Public host: $LAN_IP"
fi

set -a; # shellcheck disable=SC1090
source "$ENVF"; set +a
mkdir -p "$MDM_DATA"

echo "---------------------------------------------------------------"
echo " SFT MDM admin UI starting"
echo "   this Mac:     http://127.0.0.1:$PORT/admin"
echo "   other Mac:    http://$LAN_IP:$PORT/admin   (same Wi-Fi/LAN)"
echo "   first run:    open .../setup and use the setup code below"
echo "---------------------------------------------------------------"
exec uvicorn sftmdm.web:app --app-dir app --host 0.0.0.0 --port "$PORT"
