#!/usr/bin/env bash
# Apply optimal Technitium DNS settings via API
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=load-config.sh
source "$SCRIPT_DIR/load-config.sh"
exec python3 "$SCRIPT_DIR/technitium-optimize.py" "$@"
