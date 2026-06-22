#!/usr/bin/env bash
# Emergency: restore GL.iNet WiFi when clients cannot connect
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
PY="${SKILL_DIR}/.venv/bin/python3"
[[ -x "$PY" ]] || PY=python3
source "$SCRIPT_DIR/load-config.sh"

echo "=== WiFi Emergency Restore ==="
echo "Attempting RPC login to ${GLINET_HOST}..."

if ! "$PY" "$SCRIPT_DIR/glinet_login.py" _get_sid >/dev/null 2>&1; then
  echo "RPC login failed. Use PHYSICAL recovery:"
  echo "  1. Plug MacBook into router with Ethernet cable"
  echo "  2. Open http://192.168.8.1"
  echo "  3. WIRELESS → enable all bands → Bandwidth Auto → Channel Auto → Apply"
  echo "  4. Or: SYSTEM → Reset → Reset Wireless Settings"
  exit 1
fi

echo "Login OK. Reverting 5GHz to safe defaults (Auto channel, HE40)..."

"$PY" "$SCRIPT_DIR/glinet_login.py" wifi set_config '{
  "device": "radio1",
  "band": "5g",
  "enabled": true,
  "htmode": "HE40",
  "channel": "auto",
  "bandwidth": "auto"
}' 2>/dev/null || true

for mod in wifi wireless mlo; do
  "$PY" "$SCRIPT_DIR/glinet_login.py" "$mod" set_config '{
    "enabled": true,
    "channel": "auto",
    "htmode": "auto",
    "bandwidth": "auto"
  }' 2>/dev/null && echo "Patched $mod" || true
  "$PY" "$SCRIPT_DIR/glinet_login.py" "$mod" reload '{}' 2>/dev/null || true
  "$PY" "$SCRIPT_DIR/glinet_login.py" "$mod" restart '{}' 2>/dev/null || true
done

echo "Done. Wait 60s, then reconnect to KDMesh1512-5G or KDMesh1512-MLO."
echo "If still broken: power-cycle router (unplug 30s)."
