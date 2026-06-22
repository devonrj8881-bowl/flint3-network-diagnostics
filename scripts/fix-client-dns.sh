#!/usr/bin/env bash
# Fix Mac client DNS → Technitium (192.168.8.2) and renew Wi‑Fi DHCP
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=load-config.sh
source "$SCRIPT_DIR/load-config.sh"

TECH="${TECHNITIUM_DNS_HOST:-192.168.8.2}"
BACKUP="${FLINT3_DNS_BACKUP:-1.1.1.1}"
IFACE="${FLINT3_WIFI_IFACE:-en0}"
SERVICE="${FLINT3_WIFI_SERVICE:-Wi-Fi}"

echo "=== Fix client DNS for Technitium ==="
echo ""

echo "Before — Wi‑Fi DNS servers:"
networksetup -getdnsservers "$SERVICE" 2>/dev/null || true
echo ""
echo "Before — system resolver (first nameserver):"
scutil --dns 2>/dev/null | awk '/nameserver\[0\]/{print; exit}'

echo ""
echo "1. Set Wi‑Fi DNS → ${TECH} + ${BACKUP} (clears manual 1.1.1.1-only override)"
sudo networksetup -setdnsservers "$SERVICE" "$TECH" "$BACKUP"

echo "2. Renew DHCP on ${IFACE}..."
sudo ipconfig set "$IFACE" DHCP

echo "3. Flush DNS cache..."
sudo dscacheutil -flushcache
sudo killall -HUP mDNSResponder 2>/dev/null || true

sleep 2

echo ""
echo "After — Wi‑Fi DNS servers:"
networksetup -getdnsservers "$SERVICE"
echo ""
echo "After — resolver order:"
scutil --dns 2>/dev/null | awk '/^resolver #/{r=$0} /nameserver\[0\]/{print r; print; getline; print; print ""}' | head -20

echo ""
echo "Technitium direct:"
dig @"$TECH" google.com +time=2 +tries=1 +stats 2>&1 | tail -3

echo ""
echo "System DNS (may still show Tailscale first if enabled):"
dig google.com +time=2 +tries=1 +stats 2>&1 | tail -3

echo ""
echo "=== Tailscale (manual) ==="
echo "If dig still uses 100.100.100.100, open Tailscale → Settings → DNS"
echo "  → turn OFF 'Use Tailscale DNS' or 'Override local DNS'"
echo ""
echo "=== Wi‑Fi ! icon ==="
echo "If icon persists after DNS fix:"
echo "  sudo networksetup -setdhcp '$SERVICE'"
echo "  Toggle Wi‑Fi off/on, or reboot once."
echo ""
echo "=== Mac mini (Technitium host) ==="
echo "  • Static IP 192.168.8.2, never sleep on power"
echo "  • Firewall: allow UDP/TCP 53 from LAN"
echo "  • Test: curl -s http://127.0.0.1:5380/ | head -1"
