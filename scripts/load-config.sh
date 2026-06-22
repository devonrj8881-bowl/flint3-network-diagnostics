#!/usr/bin/env bash
# Load local credentials (not committed). Env vars already set take precedence.
_SKILL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
_LOCAL_CONFIG="$_SKILL_DIR/config.local.sh"
if [[ -f "$_LOCAL_CONFIG" ]]; then
  # shellcheck source=/dev/null
  source "$_LOCAL_CONFIG"
fi
unset _SKILL_DIR _LOCAL_CONFIG
