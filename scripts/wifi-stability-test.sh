#!/usr/bin/env bash
# Per-SSID WiFi stability test — run after joining each mesh network.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=load-config.sh
source "$SCRIPT_DIR/load-config.sh"

GATEWAY="${GLINET_HOST:-192.168.8.1}"
DNS_HOST="${TECHNITIUM_DNS_HOST:-192.168.8.2}"
WAN="${FLINT3_WAN_PING:-1.1.1.1}"
COUNT="${FLINT3_PING_COUNT:-60}"
INTERVAL="${FLINT3_PING_INTERVAL:-0.5}"
REPORT_DIR="${FLINT3_REPORT_DIR:-/tmp/flint3-wifi-$(date +%Y%m%d-%H%M%S)}"

usage() {
  cat <<EOF
Usage: $0 [--count N] [--interval SEC] [--report-dir DIR]

Join a WiFi network first, then run this script. Repeat for each SSID:
  KDMesh1512-MLO | KDMesh1512-5G | KDMesh1512-2.4 | KDMesh1512-IOT

Writes ping stats and WiFi link info to REPORT_DIR (default: /tmp/flint3-wifi-*).
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --count) COUNT="$2"; shift 2 ;;
    --interval) INTERVAL="$2"; shift 2 ;;
    --report-dir) REPORT_DIR="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
done

mkdir -p "$REPORT_DIR"

current_ssid() {
  networksetup -getairportnetwork en0 2>/dev/null | sed 's/^Current Wi-Fi Network: //' || echo "disconnected"
}

wifi_summary() {
  system_profiler SPAirPortDataType 2>/dev/null | python3 -c "
import re, sys
text = sys.stdin.read()
m = re.search(r'Current Network Information:\s*\n\s*([^:\n]+):\s*\n(.*?)(?=\n\s{6}[A-Za-z]|\n\s{4}Other Local|\Z)', text, re.S)
if not m:
    print('SSID: (not connected)')
    sys.exit(0)
ssid = m.group(1).strip()
block = m.group(2)
def grab(pat):
    r = re.search(pat, block)
    return r.group(1).strip() if r else '—'
phy = grab(r'PHY Mode:\s*(.+)')
ch = grab(r'Channel:\s*(.+)')
sig = grab(r'Signal / Noise:\s*(-?\d+)')
rate = grab(r'Transmit Rate:\s*(\d+)')
print(f'SSID: {ssid} | PHY: {phy} | Channel: {ch} | Signal: {sig} dBm | Rate: {rate} Mbps')
"
}

scan_mesh_ssids() {
  system_profiler SPAirPortDataType 2>/dev/null | python3 -c "
import re, sys
text = sys.stdin.read()
seen = set()
for m in re.finditer(r'(KDMesh[^\n:]+):\s*\n(.*?)(?=\n\s{12}[A-Z]|\n\s{10}[A-Z]|\Z)', text, re.S):
    ssid = m.group(1).strip()
    if ssid in seen:
        continue
    seen.add(ssid)
    block = m.group(2)
    ch = re.search(r'Channel:\s*(.+)', block)
    sig = re.search(r'Signal / Noise:\s*(-?\d+)', block)
    chs = ch.group(1).strip() if ch else '—'
    sigs = sig.group(1) if sig else '—'
    print(f'  {ssid:<22}  {chs:<18}  {sigs} dBm')
"
}

ping_target() {
  local name="$1" target="$2"
  local out loss avg max std
  out=$(ping -c "$COUNT" -i "$INTERVAL" "$target" 2>&1) || true
  echo "$out" > "$REPORT_DIR/ping-${name}.txt"
  loss=$(echo "$out" | grep -o '[0-9.]*% packet loss' | head -1 | awk '{print $1}' || echo "100%")
  avg=$(echo "$out" | sed -n 's/.*= [0-9.]*\/\([0-9.]*\)\/.*/\1/p' | head -1)
  max=$(echo "$out" | sed -n 's/.*= [0-9.]*\/[0-9.]*\/\([0-9.]*\)\/.*/\1/p' | head -1)
  std=$(echo "$out" | sed -n 's/.*stddev = [0-9.]*\/[0-9.]*\/[0-9.]*\/\([0-9.]*\) ms.*/\1/p' | head -1)
  [[ -z "$avg" ]] && avg="—"
  [[ -z "$max" ]] && max="—"
  [[ -z "$std" ]] && std="—"
  printf "%-12s  avg=%6s ms  max=%6s ms  stddev=%6s ms  loss=%s\n" "$name" "$avg" "$max" "$std" "$loss"
}

SSID="$(current_ssid)"
SUMMARY="$REPORT_DIR/summary.txt"

{
  echo "=== Flint3 WiFi stability test ==="
  echo "Time: $(date)"
  echo ""
  echo "--- Current link ---"
  wifi_summary
  echo ""
  echo "--- Visible KDMesh SSIDs (join each, re-run this script) ---"
  printf "  %-22s  %-18s  %s\n" "SSID" "Channel" "Signal"
  scan_mesh_ssids || echo "  (scan failed — enable WiFi)"
  echo ""
  echo "--- ${COUNT} pings @ ${INTERVAL}s interval ---"
} | tee "$SUMMARY"

ping_target "gateway" "$GATEWAY" | tee -a "$SUMMARY"
ping_target "wan" "$WAN" | tee -a "$SUMMARY"
ping_target "technitium" "$DNS_HOST" | tee -a "$SUMMARY"

{
  echo ""
  echo "--- DNS resolver (scutil) ---"
  scutil --dns 2>/dev/null | awk '/nameserver\[0\]/ {print; getline; print}' | head -6
  echo ""
  echo "Report: $REPORT_DIR"
} | tee -a "$SUMMARY"

# Flag unstable links (jitter or loss)
if grep -qE 'loss=[1-9]|stddev=[2-9][0-9]|max=[1-9][0-9]{2,}' "$SUMMARY" 2>/dev/null; then
  echo ""
  echo "⚠ Unstable link detected (high jitter or packet loss). Compare results across SSIDs."
fi

echo ""
echo "Next: join another SSID and run: $0 --report-dir $REPORT_DIR"
