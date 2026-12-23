#!/usr/bin/env bash
# SFT MDM - run NanoMDM + SCEP natively (no Docker), wired like deploy/compose.yml.
# Usage: ./local-stack.sh {start|stop|status}
set -euo pipefail
cd "$(dirname "$0")"
ROOT="$(pwd)"
BIN="$ROOT/data/bin"
LOG="$ROOT/data/logs"; mkdir -p "$LOG"
APP="http://127.0.0.1:${APP_PORT:-8000}"

[ -f .env.local ] || { echo "run ./run-local.sh once first (creates .env.local)"; exit 1; }
set -a; # shellcheck disable=SC1090
source .env.local; set +a

start() {
  # SCEP server (device certificate authority), verifier calls the app
  if ! pgrep -f "scepserver -depot $ROOT/data/scep" >/dev/null 2>&1; then
    SCEP_VERIFY_TOKEN="$SCEP_VERIFY_TOKEN" \
    SCEP_VERIFY_URL="$APP/internal/scep-verify" \
    nohup "$BIN/scepserver" -depot "$ROOT/data/scep" -port "${SCEP_PORT:-8081}" \
      -crtvalid 3650 -csrverifierexec "$BIN/scep-verify-local.sh" \
      >"$LOG/scep.log" 2>&1 &
    echo "scepserver started on :${SCEP_PORT:-8081} (log: data/logs/scep.log)"
  else echo "scepserver already running"; fi

  # NanoMDM (Apple MDM protocol), webhook + DM back to the app, signed with the HMAC key
  if ! pgrep -f "$BIN/nanomdm" >/dev/null 2>&1; then
    nohup "$BIN/nanomdm" \
      -storage filekv -storage-dsn "$ROOT/data/nanomdm/dbkv" \
      -ca "$ROOT/data/scep/ca.pem" \
      -api "$NANOMDM_API_KEY" \
      -webhook-url "$APP/internal/webhook" -webhook-hmac-key "$WEBHOOK_HMAC_KEY" \
      -dm "$APP/internal/ddm/" -dm-send-hmac-key "$WEBHOOK_HMAC_KEY" \
      -listen "127.0.0.1:${NANOMDM_PORT:-9000}" \
      >"$LOG/nanomdm.log" 2>&1 &
    echo "nanomdm started on 127.0.0.1:${NANOMDM_PORT:-9000} (log: data/logs/nanomdm.log)"
  else echo "nanomdm already running"; fi
}

stop() {
  pkill -f "scepserver -depot $ROOT/data/scep" 2>/dev/null && echo "scepserver stopped" || echo "scepserver not running"
  pkill -f "$BIN/nanomdm" 2>/dev/null && echo "nanomdm stopped" || echo "nanomdm not running"
}

status() {
  pgrep -fl "scepserver -depot $ROOT/data/scep" || echo "scepserver: not running"
  pgrep -fl "$BIN/nanomdm" || echo "nanomdm: not running"
  echo "--- nanomdm /version ---"; curl -fsS "http://127.0.0.1:${NANOMDM_PORT:-9000}/version" 2>/dev/null || echo "(not reachable)"
}

case "${1:-start}" in
  start) start ;;
  stop) stop ;;
  status) status ;;
  *) echo "usage: $0 {start|stop|status}"; exit 1 ;;
esac
