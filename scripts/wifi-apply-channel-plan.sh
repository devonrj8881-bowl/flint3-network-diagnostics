#!/usr/bin/env bash
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
PY="${SKILL_DIR}/.venv/bin/python3"
[[ -x "$PY" ]] || PY=python3
exec "$PY" "$SCRIPT_DIR/wifi-apply-channel-plan.py" "$@"
