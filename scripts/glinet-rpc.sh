#!/usr/bin/env bash
# GL.iNet Flint 3 JSON-RPC helper
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
# shellcheck source=load-config.sh
source "$SCRIPT_DIR/load-config.sh"

PY="${SKILL_DIR}/.venv/bin/python3"
if [[ ! -x "$PY" ]]; then
  PY=python3
fi

HOST="${GLINET_HOST:-192.168.8.1}"
SID_CACHE="${TMPDIR:-/tmp}/glinet-sid-${HOST}.cache"
SID_TTL=1800

die() { echo "glinet-rpc: $*" >&2; exit 1; }

get_sid() {
  if [[ -f "$SID_CACHE" ]]; then
    local age now mtime sid
    now=$(date +%s)
    mtime=$(stat -f %m "$SID_CACHE" 2>/dev/null || stat -c %Y "$SID_CACHE" 2>/dev/null || echo 0)
    age=$((now - mtime))
    if (( age < SID_TTL )); then
      sid=$(cat "$SID_CACHE")
      [[ -n "$sid" ]] && { echo "$sid"; return; }
    fi
  fi
  [[ -n "${GLINET_PASSWORD:-}" ]] || die "Set GLINET_PASSWORD (router admin password)"
  local sid
  sid=$("$PY" "$SCRIPT_DIR/glinet_login.py" _get_sid 2>&1) || die "login failed: $sid"
  echo "$sid" > "$SID_CACHE"
  echo "$sid"
}

call() {
  local module="${1:?module}" method="${2:?method}" args="${3:-{}}"
  "$PY" "$SCRIPT_DIR/glinet_login.py" "$module" "$method" "$args"
}

if [[ "${1:-}" == "_get_sid" ]]; then
  get_sid
  exit 0
fi

if [[ $# -lt 2 ]]; then
  echo "Usage: $0 <module> <method> [json_args]" >&2
  exit 1
fi

call "$1" "$2" "${3:-{}}"
