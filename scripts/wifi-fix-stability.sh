#!/usr/bin/env bash
# Disable MLO, set TX high, tune 5GHz for WiFi stability (single Flint 3 AP)
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
PY="${SKILL_DIR}/.venv/bin/python3"
[[ -x "$PY" ]] || PY=python3
exec "$PY" "$SCRIPT_DIR/wifi-fix-stability.py" "$@"
