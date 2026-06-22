#!/usr/bin/env bash
# Install: ln -sf ~/.cursor/skills/flint3-network-diagnostics/bin/network-check.sh ~/Projects/network-check.sh
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec "${ROOT}/scripts/health-check.sh" "$@"
