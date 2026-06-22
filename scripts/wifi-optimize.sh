#!/usr/bin/env bash
# Optimize Flint 3 / mesh 5GHz WiFi throughput
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec python3 "$SCRIPT_DIR/wifi-optimize.py" "$@"
