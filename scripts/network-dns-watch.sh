#!/usr/bin/env bash
# Log DNS failures between Technitium (Mac mini) and Cloudflare direct.
# Run: bash ~/Projects/network-dns-watch.sh
#      bash ~/.cursor/skills/flint3-network-diagnostics/scripts/network-dns-watch.sh
# Stop with Ctrl+C. Review: tail -f ~/Projects/logs/dns-watch.log

set -u

LOG_DIR="${HOME}/Projects/logs"
LOG_FILE="${LOG_DIR}/dns-watch.log"
TECH_DNS="${TECH_DNS:-192.168.8.2}"
FALLBACK_DNS="${FALLBACK_DNS:-149.112.112.112}"
TEST_HOST="${TEST_HOST:-agent.api5.cursor.sh}"
INTERVAL="${INTERVAL:-30}"

mkdir -p "$LOG_DIR"

log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" | tee -a "$LOG_FILE"
}

dig_check() {
  local server="$1"
  local out
  out=$(dig "@${server}" "$TEST_HOST" +time=2 +tries=1 2>&1)
  if echo "$out" | grep -qE 'timed out|connection refused|no servers could be reached'; then
    return 1
  fi
  echo "$out" | awk -F': ' '/Query time:/{print $2; exit}'
}

log "Starting DNS watch — technitium=${TECH_DNS} fallback=${FALLBACK_DNS} host=${TEST_HOST} interval=${INTERVAL}s"

while true; do
  tech_ms=$(dig_check "$TECH_DNS" || echo "FAIL")
  cf_ms=$(dig_check "$FALLBACK_DNS" || echo "FAIL")

  if [[ "$tech_ms" == "FAIL" && "$cf_ms" != "FAIL" ]]; then
    log "ALERT technitium=FAIL fallback=${cf_ms} — mini DNS down, upstream OK"
  elif [[ "$tech_ms" == "FAIL" && "$cf_ms" == "FAIL" ]]; then
    log "ALERT technitium=FAIL fallback=FAIL — broader network issue"
  elif [[ "$tech_ms" != "FAIL" && "$cf_ms" != "FAIL" ]]; then
    log "ok technitium=${tech_ms} fallback=${cf_ms}"
  else
    log "warn technitium=${tech_ms} fallback=${cf_ms}"
  fi

  sleep "$INTERVAL"
done
