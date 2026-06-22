#!/usr/bin/env bash
# Full network diagnostic for GL.iNet Flint 3
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=load-config.sh
source "$SCRIPT_DIR/load-config.sh"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
HOST="${GLINET_HOST:-192.168.8.1}"
REPORT_DIR="${FLINT3_REPORT_DIR:-/tmp/flint3-diag-$(date +%Y%m%d-%H%M%S)}"
VERIFY_MODE=false
ROUTER_ONLY=false

for arg in "$@"; do
  case "$arg" in
    --verify) VERIFY_MODE=true ;;
    --router) ROUTER_ONLY=true ;;
  esac
done

if $VERIFY_MODE; then
  REPORT_DIR="/tmp/flint3-diag-verify-$(date +%Y%m%d-%H%M%S)"
fi

mkdir -p "$REPORT_DIR"
REPORT="$REPORT_DIR/report.json"
SUMMARY="$REPORT_DIR/summary.txt"

log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$SUMMARY"; }

avg_ms() {
  # args: list of ms values
  python3 -c "
import sys
vals=[float(x) for x in sys.argv[1:] if x.replace('.','',1).isdigit()]
print(f'{sum(vals)/len(vals):.1f}' if vals else '0')
" "$@" 2>/dev/null || echo "0"
}

ping_stats() {
  local target="$1" count="${2:-10}"
  local out loss avg
  out=$(ping -c "$count" -i 0.2 "$target" 2>&1) || true
  echo "$out" > "$REPORT_DIR/ping-${target//\./_}.txt"
  loss=$(echo "$out" | grep -o '[0-9.]*% packet loss' | head -1 | awk '{print $1}' || echo "100%")
  # macOS: round-trip min/avg/max/stddev = 1.2/3.4/5.6/0.7 ms
  # Linux: rtt min/avg/max/mdev = 1.2/3.4/5.6/0.7 ms
  avg=$(echo "$out" | sed -n 's/.*= [0-9.]*\/\([0-9.]*\)\/.*/\1/p' | head -1)
  [[ -z "$avg" || "$avg" == "ms" ]] && avg="0"
  echo "${avg}|${loss}"
}

dns_timing() {
  local domain="$1"
  python3 - <<PY
import socket, time
domain = "$domain"
start = time.perf_counter()
try:
    socket.getaddrinfo(domain, 443, type=socket.SOCK_STREAM)
    ms = (time.perf_counter() - start) * 1000
    print(f"{ms:.1f}")
except Exception:
    print("9999")
PY
}

technitium_dns_ms() {
  local server="${1:-${TECHNITIUM_DNS_HOST:-192.168.8.1}}" domain="${2:-cloudflare.com}"
  if command -v dig &>/dev/null; then
    dig +time=2 +tries=1 "@${server}" "$domain" A +stats 2>/dev/null \
      | awk '/Query time/ { print $4; exit }'
  else
    echo "9999"
  fi
}

technitium_checks() {
  local t_host="${TECHNITIUM_DNS_HOST:-192.168.8.1}"
  local t_port="${TECHNITIUM_WEB_PORT:-5380}"
  local cold_ms warm_ms sys_uses_tech="unknown"

  log "Technitium DNS (${t_host})..."

  # Cold query (unique name → cache miss / upstream)
  cold_ms=$(technitium_dns_ms "$t_host" "diag-cold-$(date +%s).invalid")
  [[ -z "$cold_ms" ]] && cold_ms="9999"

  # Warm query: run twice — first primes cache, second measures hit
  technitium_dns_ms "$t_host" "cloudflare.com" >/dev/null
  warm_ms=$(technitium_dns_ms "$t_host" "cloudflare.com")
  [[ -z "$warm_ms" ]] && warm_ms="9999"

  log "  Technitium cold (cache miss): ${cold_ms}ms"
  log "  Technitium warm (cached): ${warm_ms}ms"

  if grep -q "$t_host" "$REPORT_DIR/dns-config.txt" 2>/dev/null; then
    sys_uses_tech="yes"
    log "  macOS resolver: using ${t_host} ✓"
  else
    sys_uses_tech="no"
    log "  macOS resolver: NOT using ${t_host} — check DHCP DNS"
  fi

  if curl -sk -m 3 "https://${t_host}:${t_port}/" -o /dev/null -w "%{http_code}" 2>/dev/null | grep -qE '200|301|302|401|403'; then
    log "  Technitium web UI (https://${t_port}): reachable"
  elif curl -s -m 3 "http://${t_host}:${t_port}/" -o /dev/null -w "%{http_code}" 2>/dev/null | grep -qE '200|301|302|401|403'; then
    log "  Technitium web UI (http://${t_port}): reachable"
  else
    log "  Technitium web UI (:${t_port}): not reachable from this client"
  fi

  TECH_COLD="$cold_ms"
  TECH_WARM="$warm_ms"
  TECH_SYS="$sys_uses_tech"
}

mtu_test() {
  local target="${1:-1.1.1.1}"
  local size result
  for size in 1472 1464 1452 1400; do
    if ping -c 1 -D -s "$size" "$target" &>/dev/null; then
      echo "$((size + 28))"
      return
    fi
  done
  echo "unknown"
}

wifi_info() {
  local iface="/System/Library/PrivateFrameworks/Apple80211.framework/Versions/Current/Resources/airport"
  local outfile="$REPORT_DIR/wifi-info.txt"
  {
    if [[ -x "$iface" ]]; then
      "$iface" -I 2>/dev/null
      "$iface" -s 2>/dev/null | head -20
    elif system_profiler SPAirPortDataType &>/dev/null; then
      system_profiler SPAirPortDataType 2>/dev/null
    elif [[ ${EUID:-$(id -u)} -eq 0 ]] && command -v wdutil &>/dev/null; then
      wdutil info 2>/dev/null
    else
      networksetup -getairportnetwork en0 2>/dev/null || true
      echo "wifi: limited info (no airport/wdutil without sudo)"
    fi
  } > "$outfile" 2>&1 || echo "wifi: unavailable" > "$outfile"

  # One-line summary to console; full dump in wifi-info.txt
  python3 - "$outfile" <<'PY' 2>/dev/null || cat "$outfile" | head -3
import re, sys
text = open(sys.argv[1]).read()
ssid = re.search(r'Current Network Information:\s*\n\s*([^:\n]+):', text)
ssid = ssid.group(1).strip() if ssid else "unknown"
ch = re.search(r'Channel: (\d+ \(5GHz[^)]*\)|\d+ \(2GHz[^)]*\)|\d+)', text)
ch = ch.group(1) if ch else "?"
sig = re.search(r'Signal / Noise: (-?\d+ dBm)', text)
sig = sig.group(1) if sig else "?"
rate = re.search(r'Transmit Rate: (\d+)', text)
rate = f"{rate.group(1)} Mbps" if rate else "?"
print(f"WiFi: {ssid} | ch {ch} | {sig} | {rate} (full scan → wifi-info.txt)")
PY
}

router_health() {
  if [[ ! -x "$SCRIPT_DIR/glinet-rpc.sh" ]]; then
    log "Router RPC: glinet-rpc.sh missing"
    return
  fi
  if [[ -z "${GLINET_PASSWORD:-}" ]]; then
    log "Router RPC: skipped (GLINET_PASSWORD not set)"
    return
  fi

  log "Querying router via JSON-RPC..."
  local rpc_failed=false
  for pair in "system get_status" "network get_status" "wifi get_status"; do
    set -- $pair
    local mod="$1" meth="$2" out
    if out=$("$SCRIPT_DIR/glinet-rpc.sh" "$mod" "$meth" 2>&1); then
      echo "$out" > "$REPORT_DIR/rpc-${mod}-${meth}.json"
    else
      echo "$out" > "$REPORT_DIR/rpc-${mod}-${meth}.json"
      rpc_failed=true
      if echo "$out" | grep -qE 'Access denied|Login fail|over limit'; then
        log "Router RPC auth failed — check GLINET_PASSWORD (router admin UI password)"
        if echo "$out" | grep -q 'over limit'; then
          local wait_secs
          wait_secs=$(echo "$out" | sed -n 's/.*"wait":\([0-9]*\).*/\1/p' | head -1)
          if [[ -n "$wait_secs" && "$wait_secs" -gt 0 ]]; then
            log "Router rate-limited logins — wait ${wait_secs}s (~$(( (wait_secs + 59) / 60 )) min)"
          else
            log "Router rate-limited logins — wait ~10 min before retrying"
          fi
        fi
        break
      fi
    fi
  done

  if ! $rpc_failed; then
    if "$SCRIPT_DIR/glinet-rpc.sh" adguardhome get_config &>/dev/null; then
      "$SCRIPT_DIR/glinet-rpc.sh" adguardhome get_config > "$REPORT_DIR/rpc-adguardhome-get_config.json" 2>&1 || true
    fi
  fi
}

write_report() {
  local gw_avg="$1" gw_loss="$2" wan_avg="$3" wan_loss="$4" dns_ms="$5" mtu="$6"
  local verify_py="False"
  [[ "$VERIFY_MODE" == "true" ]] && verify_py="True"
  gw_avg="${gw_avg:-0}"
  wan_avg="${wan_avg:-0}"
  dns_ms="${dns_ms:-0}"
  local tech_cold="${TECH_COLD:-0}" tech_warm="${TECH_WARM:-0}" tech_sys="${TECH_SYS:-unknown}"
  local tech_host="${TECHNITIUM_DNS_HOST:-192.168.8.1}"
  python3 - <<PY
import json, glob, os
report = {
    "host": "$HOST",
    "verify_mode": $verify_py,
    "gateway": {"avg_ms": float("$gw_avg"), "loss": "$gw_loss"},
    "wan": {"avg_ms": float("$wan_avg"), "loss": "$wan_loss", "target": "1.1.1.1"},
    "dns_lookup_ms": float("$dns_ms"),
    "technitium": {
        "host": "$tech_host",
        "cold_ms": float("$tech_cold") if "$tech_cold".replace(".","").isdigit() else 9999,
        "warm_ms": float("$tech_warm") if "$tech_warm".replace(".","").isdigit() else 9999,
        "macos_uses_technitium": "$tech_sys",
    },
    "mtu": "$mtu",
    "report_dir": "$REPORT_DIR",
}
for f in glob.glob("$REPORT_DIR/rpc-*.json"):
    key = os.path.basename(f).replace(".json", "")
    try:
        with open(f) as fh:
            report[key] = json.load(fh)
    except Exception:
        with open(f) as fh:
            report[key] = {"raw": fh.read()}
with open("$REPORT", "w") as fh:
    json.dump(report, fh, indent=2)
PY
}

analyze_and_recommend() {
  python3 - "$REPORT" <<'PY'
import json, sys
with open(sys.argv[1]) as f:
    r = json.load(f)

issues = []
recs = []

gw = r.get("gateway", {}).get("avg_ms", 0)
gw_loss = r.get("gateway", {}).get("loss", "0%")
wan = r.get("wan", {}).get("avg_ms", 0)
dns = r.get("dns_lookup_ms", 9999)
tech = r.get("technitium", {})
tech_cold = tech.get("cold_ms", 0)
tech_warm = tech.get("warm_ms", 0)
tech_host = tech.get("host", "192.168.8.1")
tech_sys = tech.get("macos_uses_technitium", "unknown")

if float(str(gw_loss).rstrip("%") or 0) > 2:
    issues.append(f"Gateway packet loss {gw_loss}")
    recs.append("Check WiFi signal, move closer, or use Ethernet")
if gw > 15:
    issues.append(f"High gateway latency {gw}ms")
    recs.append("Investigate WiFi congestion or router CPU load")
if wan > 80:
    issues.append(f"High WAN latency {wan}ms")
    recs.append("Traceroute to ISP; check modem")

# Technitium-aware DNS analysis (keep Technitium; optimize chain)
if tech_sys == "no":
    issues.append(f"macOS not using Technitium ({tech_host})")
    recs.append(f"Set Flint 3 DHCP DNS to {tech_host} only; renew DHCP lease")
if tech_warm and tech_warm > 50:
    issues.append(f"Technitium warm lookup slow ({tech_warm}ms)")
    recs.append("Technitium UI: enable cache/prefetch; verify cache hit on repeat queries")
if tech_cold and tech_cold > 200:
    issues.append(f"Technitium cold lookup slow ({tech_cold}ms)")
    recs.append("Technitium UI: set fast DoH upstream (Cloudflare/Quad9), not ISP DNS")
if dns > 200 and tech_warm and tech_warm < 50:
    issues.append(f"System DNS slow ({dns}ms) but Technitium fast ({tech_warm}ms)")
    recs.append("Remove AdGuard DNS double-hop; point clients directly to Technitium")
elif dns > 200 and (not tech_warm or tech_warm > 200):
    issues.append(f"Slow DNS end-to-end ({dns}ms)")
    recs.append("Optimize Technitium upstream + disable AdGuard DNS on Flint 3")

print("=== ANALYSIS (Technitium DNS) ===")
if not issues:
    print("No major issues detected by thresholds.")
else:
    for i in issues:
        print(f"  ISSUE: {i}")
    print("Recommendations:")
    for rec in recs:
        print(f"  → {rec}")
PY
}

# --- Main ---
log "Flint 3 diagnostic → $REPORT_DIR"
log "Target router: $HOST"

if ! $ROUTER_ONLY; then
  log "Phase 1: Client baseline"

  if ! ping -c 1 -t 2 "$HOST" &>/dev/null; then
    log "ERROR: Cannot reach $HOST — connect to Flint 3 LAN first"
    exit 1
  fi

  IFS='|' read -r gw_avg gw_loss <<< "$(ping_stats "$HOST" 10)"
  IFS='|' read -r wan_avg wan_loss <<< "$(ping_stats "1.1.1.1" 10)"
  ping_stats "8.8.8.8" 5 >/dev/null || true

  dns_ms=$(dns_timing "cloudflare.com")
  mtu=$(mtu_test "1.1.1.1")

  scutil --dns 2>/dev/null | head -40 > "$REPORT_DIR/dns-config.txt" || true

  TECH_COLD=0 TECH_WARM=0 TECH_SYS=unknown
  technitium_checks

  log "Gateway: ${gw_avg}ms avg, loss ${gw_loss}"
  log "WAN (1.1.1.1): ${wan_avg}ms avg, loss ${wan_loss}"
  log "DNS lookup (system): ${dns_ms}ms"
  log "MTU: ${mtu}"

  netstat -rn 2>/dev/null | head -20 > "$REPORT_DIR/routing.txt" || true
  wifi_info

  if command -v mtr &>/dev/null; then
    mtr -r -c 10 "$HOST" > "$REPORT_DIR/mtr-gateway.txt" 2>&1 || true
    mtr -r -c 10 1.1.1.1 > "$REPORT_DIR/mtr-wan.txt" 2>&1 || true
  fi

  if command -v traceroute &>/dev/null; then
    traceroute -m 15 1.1.1.1 > "$REPORT_DIR/traceroute-wan.txt" 2>&1 || true
  fi
else
  gw_avg=0; gw_loss="0%"; wan_avg=0; wan_loss="0%"; dns_ms=0; mtu="n/a"
fi

log "Phase 2: Router health"
router_health

write_report "$gw_avg" "$gw_loss" "$wan_avg" "$wan_loss" "$dns_ms" "$mtu"
analyze_and_recommend | tee -a "$SUMMARY"

if $VERIFY_MODE; then
  PREV=$(ls -td /tmp/flint3-diag-[0-9]*/report.json 2>/dev/null | head -1 || true)
  if [[ -n "$PREV" && -f "$PREV" ]]; then
    log "Before/after comparison:"
    python3 - "$PREV" "$REPORT" <<'PY' | tee -a "$SUMMARY"
import json, sys
before, after = json.load(open(sys.argv[1])), json.load(open(sys.argv[2]))
rows = [
    ("Gateway RTT", before["gateway"]["avg_ms"], after["gateway"]["avg_ms"], "ms"),
    ("WAN RTT", before["wan"]["avg_ms"], after["wan"]["avg_ms"], "ms"),
    ("DNS (system)", before.get("dns_lookup_ms", 0), after.get("dns_lookup_ms", 0), "ms"),
    ("Technitium warm", before.get("technitium", {}).get("warm_ms", 0), after.get("technitium", {}).get("warm_ms", 0), "ms"),
]
print("| Metric | Before | After |")
print("|--------|--------|-------|")
for name, b, a, unit in rows:
    delta = a - b
    sign = "+" if delta > 0 else ""
    print(f"| {name} | {b:.1f}{unit} | {a:.1f}{unit} | ({sign}{delta:.1f}{unit}) |")
PY
  fi
fi

log "Report: $REPORT"
log "Summary: $SUMMARY"
echo "$REPORT_DIR"
