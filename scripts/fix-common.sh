#!/usr/bin/env bash
# Apply safe latency fixes — Technitium DNS preserved as primary resolver
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=load-config.sh
source "$SCRIPT_DIR/load-config.sh"
APPLY=false

TECH_HOST="${TECHNITIUM_DNS_HOST:-192.168.8.1}"

for arg in "$@"; do
  [[ "$arg" == "--apply" ]] && APPLY=true
done

die() { echo "fix-common: $*" >&2; exit 1; }

LATEST_REPORT=$(ls -td /tmp/flint3-diag-*/report.json /tmp/flint3-diag-verify-*/report.json 2>/dev/null | head -1 || true)
[[ -n "$LATEST_REPORT" ]] || die "No diagnostic report found. Run diagnose.sh first."

[[ -n "${GLINET_PASSWORD:-}" ]] || die "Set GLINET_PASSWORD before applying router fixes"

ACTIONS=()

analyze() {
  python3 - <<PY
import json
with open("$LATEST_REPORT") as f:
    r = json.load(f)

actions = []
tech = r.get("technitium", {})
tech_host = tech.get("host", "$TECH_HOST")
tech_cold = tech.get("cold_ms", 0)
tech_warm = tech.get("warm_ms", 0)
tech_sys = tech.get("macos_uses_technitium", "unknown")
dns = r.get("dns_lookup_ms", 0)
gw = r.get("gateway", {}).get("avg_ms", 0)

def add(id_, reason, risk="low"):
    if not any(a["id"] == id_ for a in actions):
        actions.append({"id": id_, "reason": reason, "risk": risk})

# Keep Technitium — optimize chain, never replace with public DNS on clients
if tech_sys == "no":
    add("dhcp_technitium", f"DHCP should hand out Technitium ({tech_host}) only")

if dns > 200 or (tech_warm and tech_warm > 50):
    add("disable_adguard_dns", "Remove AdGuard DNS double-hop (Technitium stays primary)")

if tech_cold > 200:
    add("technitium_upstream_hint", f"Technitium cold queries slow ({tech_cold}ms) — tune upstream in Technitium UI")

if dns > 200 and tech_warm and tech_warm < 50:
    add("disable_adguard_dns", f"System DNS {dns}ms but Technitium warm {tech_warm}ms — fix DNS chain")

if gw > 15:
    add("wan_reconnect", f"High gateway latency ({gw}ms)", "low")

for k, v in r.items():
    if "adguardhome" in k and isinstance(v, dict):
        result = v.get("result", v)
        if isinstance(result, dict) and result.get("enabled"):
            add("disable_adguard_dns", "AdGuard enabled — conflicts with Technitium DNS chain")

if not actions:
    actions.append({"id": "none", "reason": "No automatic fixes needed by thresholds", "risk": "none"})

for a in actions:
    print(f"{a['id']}|{a['reason']}|{a['risk']}")
PY
}

run_action() {
  local id="$1"
  case "$id" in
    dhcp_technitium)
      echo "  → Set router + DHCP DNS to Technitium (${TECH_HOST}) — clients keep Technitium"
      if $APPLY; then
        "$SCRIPT_DIR/glinet-rpc.sh" network set_dns "{\"dns1\":\"${TECH_HOST}\",\"dns2\":\"\"}" 2>/dev/null \
          || echo "  WARN: Set manually — NETWORK → DNS → ${TECH_HOST}"
        echo "  → Also set NETWORK → DHCP → DNS Server → ${TECH_HOST}"
      fi
      ;;
    disable_adguard_dns)
      echo "  → Disable AdGuard Home DNS (Technitium remains primary resolver)"
      if $APPLY; then
        "$SCRIPT_DIR/glinet-rpc.sh" adguardhome set_config '{"enabled":false}' 2>/dev/null \
          || echo "  WARN: Disable in APPLICATIONS → AdGuard Home (Technitium handles filtering)"
      fi
      ;;
    technitium_upstream_hint)
      echo "  → Manual: Technitium UI (https://${TECH_HOST}:${TECHNITIUM_WEB_PORT:-5380})"
      echo "     Settings → Upstream: Cloudflare DoH or Quad9 DoH"
      echo "     Enable cache + prefetch; reduce blocklist count"
      ;;
    wan_reconnect)
      echo "  → Reconnecting WAN interface"
      if $APPLY; then
        "$SCRIPT_DIR/glinet-rpc.sh" network reconnect 2>/dev/null \
          || "$SCRIPT_DIR/glinet-rpc.sh" network restart 2>/dev/null \
          || echo "  WARN: WAN reconnect RPC failed — use INTERNET → Release/Renew in UI"
      fi
      ;;
    none)
      echo "  → No router changes (Technitium config may still need UI tuning)"
      ;;
  esac
}

echo "=== Flint 3 Fix Plan — Technitium DNS preserved (report: $LATEST_REPORT) ==="
echo "Primary DNS stays: ${TECH_HOST} (Technitium)"
echo "Mode: $($APPLY && echo APPLY || echo DRY-RUN)"
echo ""

while IFS='|' read -r id reason risk; do
  if [[ "$id" == "none" ]]; then
    echo "No automatic router fixes recommended."
    echo "See reference-technitium.md for Technitium UI tuning."
    exit 0
  fi
  echo "[$risk] $id: $reason"
  ACTIONS+=("$id")
done < <(analyze)

echo ""
if $APPLY; then
  echo "Applying fixes..."
  for id in "${ACTIONS[@]}"; do
    run_action "$id"
  done
  echo "Done. Run: ./scripts/diagnose.sh --verify"
else
  echo "Dry-run only. Re-run with --apply to execute."
  for id in "${ACTIONS[@]}"; do
    run_action "$id"
  done
fi
