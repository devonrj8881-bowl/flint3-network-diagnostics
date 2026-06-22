#!/usr/bin/env bash
# Home network health check — Mac client + Flint 3 router (SSH) + Technitium DNS.
# Usage:
#   ./scripts/health-check.sh           # quick (~30s)
#   ./scripts/health-check.sh --full    # + 60s WiFi stability + full diagnose
#   ./scripts/health-check.sh --router  # router + DNS only (skip long client pings)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKILL_DIR="$(dirname "$SCRIPT_DIR")"
# shellcheck source=load-config.sh
source "$SCRIPT_DIR/load-config.sh"

GATEWAY="${GLINET_HOST:-192.168.8.1}"
TECH_DNS="${TECHNITIUM_DNS_HOST:-192.168.8.2}"
QUAD9="${FLINT3_FALLBACK_DNS:-149.112.112.112}"
CURSOR_HOST="${CURSOR_DNS_TEST:-agent.api5.cursor.sh}"
LOG_DIR="${HOME}/Projects/logs"
REPORT_DIR="${FLINT3_REPORT_DIR:-${LOG_DIR}/network-check-$(date +%Y%m%d-%H%M%S)}"

MODE=quick
ISSUES=0
WARNS=0

for arg in "$@"; do
  case "$arg" in
    --full) MODE=full ;;
    --router) MODE=router ;;
    -h|--help)
      sed -n '2,8p' "$0"
      echo ""
      echo "Reports: \$HOME/Projects/logs/network-check-*"
      echo "Continuous DNS watch: bash ~/Projects/network-dns-watch.sh"
      exit 0
      ;;
  esac
done

mkdir -p "$REPORT_DIR" "$LOG_DIR"
SUMMARY="${REPORT_DIR}/summary.txt"
exec > >(tee -a "$SUMMARY") 2>&1

pass() { echo "  OK   $*"; }
warn() { echo "  WARN $*"; WARNS=$((WARNS + 1)); }
fail() { echo "  FAIL $*"; ISSUES=$((ISSUES + 1)); }

header() {
  echo ""
  echo "=== $* ==="
}

ping_stats() {
  local target="$1" count="$2"
  ping -c "$count" -i 0.3 "$target" 2>&1 | tee "${REPORT_DIR}/ping-${target//./_}.txt" | tail -1 || true
}

wifi_status() {
  system_profiler SPAirPortDataType 2>/dev/null | python3 -c "
import re, sys
text = sys.stdin.read()
blocks = re.findall(
    r'Current Network Information:\s*\n\s*([^:\n]+):\s*\n(.*?)(?=\n\s{6}[A-Za-z]|\n\s{4}Other Local|\Z)',
    text, re.S,
)
if not blocks:
    print('DISCONNECTED|||')
    sys.exit(0)
name, body = blocks[0]
name = name.strip()
ch = re.search(r'Channel: ([^\n]+)', body)
sec = re.search(r'Security: ([^\n]+)', body)
sig = re.search(r'Signal / Noise: (-?\d+ dBm)', body)
rate = re.search(r'Transmit Rate: (\d+)', body)
phy = re.search(r'PHY Mode: ([^\n]+)', body)
print('|'.join([
    name,
    (ch.group(1).strip() if ch else '?'),
    (sec.group(1).strip() if sec else '?'),
    (sig.group(1) if sig else '?'),
    (f'{rate.group(1)} Mbps' if rate else '?'),
    (phy.group(1).strip() if phy else '?'),
]))
"
}

dns_query() {
  local server="$1" host="$2"
  dig "@${server}" "$host" +time=2 +tries=1 +short 2>/dev/null | head -1
}

dns_time() {
  local server="$1" host="$2"
  dig "@${server}" "$host" +time=2 +tries=1 +stats 2>/dev/null \
    | awk '/Query time/ { print $4; exit }'
}

ssh_router() {
  ssh -o BatchMode=yes -o ConnectTimeout=5 "root@${GATEWAY}" "$@" 2>/dev/null
}

echo "Network health check — $(date)"
echo "Report: ${REPORT_DIR}"

# --- Reachability ---
header "LAN"
if ping -c 1 -t 2 "$GATEWAY" &>/dev/null; then
  pass "Gateway ${GATEWAY} reachable"
else
  fail "Cannot reach gateway ${GATEWAY} — connect to home Wi‑Fi first"
  echo ""
  echo "Done: ${ISSUES} issue(s), ${WARNS} warning(s). Report: ${REPORT_DIR}"
  exit 1
fi

if [[ "$MODE" != "router" ]]; then
  header "Wi‑Fi (this Mac)"
  IFS='|' read -r ssid channel security signal rate phy <<< "$(wifi_status)"
  scutil --dns 2>/dev/null | head -35 > "${REPORT_DIR}/dns-config.txt" || true
  system_profiler SPAirPortDataType 2>/dev/null > "${REPORT_DIR}/wifi-info.txt" || true

  if [[ "$ssid" == "DISCONNECTED" || -z "$ssid" ]]; then
    fail "Not connected to Wi‑Fi"
  else
    pass "SSID: ${ssid} | ${channel} | ${signal} | ${rate}"
    case "$ssid" in
      *-5G) pass "On 5 GHz main network (recommended for MacBook)" ;;
      *-2.4|*IOT|*Devices*) warn "On 2.4/IoT SSID — use KDMesh1512-5G for daily Mac use" ;;
      *-MLO*) warn "On MLO SSID — can be unstable; prefer KDMesh1512-5G on MacBook" ;;
      *-6G*) warn "On 6 GHz — fine for Wi‑Fi 7 phones; MacBook Air M2 has no 6 GHz radio" ;;
    esac
    echo "$channel" | grep -q '5GHz' || warn "Not on 5 GHz (channel: ${channel})"
    echo "$security" | grep -qi 'WPA2 Personal' && pass "Security: ${security}" \
      || warn "Security is ${security} — WPA2 Personal expected on 5G after tuning"
  fi

  header "Latency"
  gw_line=$(ping_stats "$GATEWAY" 20)
  loss=$(echo "$gw_line" | grep -o '[0-9.]*% packet loss' | awk '{print $1}')
  avg=$(echo "$gw_line" | sed -n 's/.*= [0-9.]*\/\([0-9.]*\)\/.*/\1/p')
  max=$(echo "$gw_line" | sed -n 's/.*= [0-9.]*\/[0-9.]*\/\([0-9.]*\)\/.*/\1/p')
  [[ -z "$avg" ]] && avg=0
  [[ -z "$max" ]] && max=0
  loss_pct=$(echo "${loss:-0}" | tr -d '%')
  if awk -v l="$loss_pct" 'BEGIN{exit !(l+0 <= 2)}'; then
    pass "Gateway ping: avg ${avg} ms, max ${max} ms, loss ${loss}"
  else
    fail "Gateway packet loss ${loss} — Wi‑Fi instability (avg ${avg} ms, max ${max} ms)"
  fi
  awk -v a="$avg" 'BEGIN{ if (a+0 > 15) exit 1; exit 0 }' || warn "High gateway latency (${avg} ms avg)"

  wan_line=$(ping_stats "1.1.1.1" 10)
  wan_loss=$(echo "$wan_line" | grep -o '[0-9.]*% packet loss' | awk '{print $1}')
  wan_avg=$(echo "$wan_line" | sed -n 's/.*= [0-9.]*\/\([0-9.]*\)\/.*/\1/p')
  pass "Internet (1.1.1.1): avg ${wan_avg:-?} ms, loss ${wan_loss:-?}"

  header "DNS"
  scutil --dns 2>/dev/null | grep -q "$TECH_DNS" && pass "macOS resolver includes Technitium ${TECH_DNS}" \
    || warn "macOS resolver may not use Technitium (${TECH_DNS}) — dev Macs often use Quad9 directly"

  for pair in "Technitium:${TECH_DNS}" "Quad9:${QUAD9}" "System:local"; do
    label="${pair%%:*}"
    server="${pair#*:}"
    if [[ "$server" == "local" ]]; then
      ans=$(dig "$CURSOR_HOST" +time=2 +tries=1 +short 2>/dev/null | head -1)
      ms=$(dig "$CURSOR_HOST" +time=2 +tries=1 +stats 2>/dev/null | awk '/Query time/ { print $4; exit }')
    else
      ans=$(dns_query "$server" "$CURSOR_HOST")
      ms=$(dns_time "$server" "$CURSOR_HOST")
    fi
    if [[ -n "$ans" && "$ans" != *"connection refused"* ]]; then
      pass "${label} ${CURSOR_HOST} → ${ans} (${ms:-?} ms)"
    else
      fail "${label} ${CURSOR_HOST} — no answer (Cursor Agent may fail)"
    fi
  done

  tech_warm=$(dns_time "$TECH_DNS" "cloudflare.com")
  [[ -n "$tech_warm" && "$tech_warm" -lt 100 ]] 2>/dev/null \
    && pass "Technitium cache hit ~${tech_warm} ms" \
    || warn "Technitium lookup slow (${tech_warm:-?} ms)"
fi

# --- Router (SSH) ---
header "Flint 3 router"
if ssh_router "true"; then
  pass "SSH to root@${GATEWAY} OK"
  ssh_router "
    echo '--- radios ---'
    for ifc in wlan0 wlan1 wlan2; do
      iwinfo \$ifc info 2>/dev/null | grep -E 'ESSID|Channel|HT Mode|Encryption' | sed 's/^/  /'
    done
    echo '--- config ---'
    echo \"  2G ch=\$(uci get wireless.wifi0.channel) ht=\$(uci get wireless.wifi0.htmode) hw=\$(uci get wireless.wifi0.hwmode)\"
    echo \"  5G ch=\$(uci get wireless.wifi1.channel) ht=\$(uci get wireless.wifi1.htmode) hw=\$(uci get wireless.wifi1.hwmode) sae=\$(uci get wireless.wifi5g.sae)\"
    echo \"  6G ch=\$(uci get wireless.wifi2.channel) ht=\$(uci get wireless.wifi2.htmode)\"
    echo \"  MLO mld0=\$(uci get mlo.mld0.disabled) steering=\$(uci get ssid-steering.global.enable)\"
    echo \"  DHCP DNS=\$(uci get dhcp.@dnsmasq[0].server)\"
  " > "${REPORT_DIR}/router-status.txt" 2>&1 || true
  cat "${REPORT_DIR}/router-status.txt"

  # Validate channel plan
  plan=$(ssh_router 'printf "%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n" \
    "$(uci get wireless.wifi0.channel)" \
    "$(uci get wireless.wifi1.channel)" \
    "$(uci get wireless.wifi1.htmode)" \
    "$(uci get wireless.wifi1.hwmode)" \
    "$(uci get wireless.wifi5g.sae)" \
    "$(uci get wireless.wifi2.channel)" \
    "$(uci get wireless.wifi2.htmode)" \
    "$(uci get mlo.mld0.disabled)" \
    "$(uci get ssid-steering.global.enable)" \
    "$(uci get dhcp.@dnsmasq[0].server | tr " " ",")"' || true)
  IFS='|' read -r ch2 ch5 ht5 hw5 sae5 ch6 ht6 mlo steer dns_servers <<< "$plan"
  [[ "$ch2" == "1" ]] && pass "2.4 GHz channel 1" || warn "2.4 GHz channel is ${ch2} (recommended: 1)"
  [[ "$ch5" == "157" || "$ch5" == "161" ]] && pass "5 GHz channel ${ch5}" || warn "5 GHz channel ${ch5} (recommended: 157 or 161)"
  [[ "$ht5" == "HT80" ]] && pass "5 GHz width 80 MHz" || warn "5 GHz width ${ht5} (recommended: HT80)"
  [[ "$hw5" == "11axa" ]] && pass "5 GHz Wi‑Fi 6 mode (11axa)" || warn "5 GHz hwmode ${hw5} (MacBook: use 11axa not 11bea)"
  [[ "$sae5" == "0" ]] && pass "5 GHz WPA2-only (SAE off)" || warn "5 GHz SAE=${sae5} — WPA3 mixed can break MacBook 5G"
  [[ "$ch6" == "101" || "$ch6" == "133" ]] && pass "6 GHz channel ${ch6}" || warn "6 GHz channel ${ch6} (recommended: 101 or 133)"
  [[ "$ht6" == "HT160" ]] && pass "6 GHz width 160 MHz" || warn "6 GHz width ${ht6} (recommended: HT160, not HT320)"
  [[ "$mlo" == "1" ]] && pass "MLO disabled" || warn "MLO may be enabled (mld0.disabled=${mlo})"
  [[ "$steer" == "0" ]] && pass "SSID steering off" || warn "SSID steering on — can cause band hops"
  echo "$dns_servers" | tr ',' ' ' | grep -q "$TECH_DNS" && pass "DHCP primary DNS ${TECH_DNS}" || warn "DHCP DNS missing Technitium"
  echo "$dns_servers" | tr ',' ' ' | grep -q "$QUAD9" && pass "DHCP backup DNS ${QUAD9}" || warn "DHCP backup DNS missing Quad9"

  mac_mac=$(ifconfig en0 2>/dev/null | awk '/ether/{print $2; exit}')
  if [[ -n "$mac_mac" ]]; then
    kicks=$(ssh_router "logread 2>/dev/null | grep -i '${mac_mac}' | grep -iE 'kick|excessive retries' | tail -3")
    if [[ -n "$kicks" ]]; then
      fail "Recent Wi‑Fi kicks for this Mac on 5G:"
      echo "$kicks" | sed 's/^/    /'
    else
      pass "No recent excessive-retry kicks for ${mac_mac}"
    fi
  fi
else
  warn "SSH to router unavailable — skipping router checks (RPC may still work via diagnose.sh)"
fi

# --- Full mode extras ---
if [[ "$MODE" == "full" ]]; then
  header "Wi‑Fi stability (60s)"
  if [[ -x "${SCRIPT_DIR}/wifi-stability-test.sh" ]]; then
    FLINT3_REPORT_DIR="${REPORT_DIR}/stability" FLINT3_PING_COUNT=60 \
      "${SCRIPT_DIR}/wifi-stability-test.sh" || warn "Stability test reported issues"
  fi
  if [[ -x "${SCRIPT_DIR}/diagnose.sh" ]]; then
    header "Full diagnose.sh"
    FLINT3_REPORT_DIR="${REPORT_DIR}/diagnose" "${SCRIPT_DIR}/diagnose.sh" || true
  fi
fi

header "Summary"
echo "Issues: ${ISSUES}  Warnings: ${WARNS}"
echo "Report saved: ${REPORT_DIR}"
echo ""
echo "Quick commands:"
echo "  bash ~/Projects/network-check.sh          # this check"
echo "  bash ~/Projects/network-check.sh --full   # + 60s stability + RPC diagnose"
echo "  bash ~/Projects/network-dns-watch.sh      # continuous DNS monitor (Ctrl+C to stop)"
echo "  tail -f ~/Projects/logs/dns-watch.log"

[[ "$ISSUES" -eq 0 ]]
