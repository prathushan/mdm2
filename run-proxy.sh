#!/usr/bin/env bash
# SFT MDM - run the local TLS reverse proxy (Caddy) on :443. Needs root to bind 443.
#   sudo ./run-proxy.sh         # run in foreground (Ctrl+C to stop)
#   sudo ./run-proxy.sh stop    # stop a background one
set -euo pipefail
cd "$(dirname "$0")"
CADDY="./data/bin/caddy"
CF="./Caddyfile.local"

if [ "${1:-run}" = "stop" ]; then
  pkill -f "caddy run --config $CF" 2>/dev/null && echo "proxy stopped" || echo "proxy not running"
  exit 0
fi
# validate config, then run
"$CADDY" validate --config "$CF" >/dev/null && echo "Caddyfile OK"
echo "Starting HTTPS reverse proxy on :443  (https://192.168.1.10)"
exec "$CADDY" run --config "$CF"
