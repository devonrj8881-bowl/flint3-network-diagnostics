#!/usr/bin/env bash
# Verify GL.iNet RPC login (no changes applied)
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
PY="${SKILL_DIR}/.venv/bin/python3"
[[ -x "$PY" ]] || PY=python3
# shellcheck source=load-config.sh
source "$SCRIPT_DIR/load-config.sh"

echo "Testing RPC login to ${GLINET_HOST:-192.168.8.1}..."
if "$PY" "$SCRIPT_DIR/glinet_login.py" system get_status 2>&1 | head -5; then
  echo "OK: RPC login works."
else
  echo "FAILED — check GLINET_PASSWORD in config.local.sh matches https://192.168.8.1"
  exit 1
fi
