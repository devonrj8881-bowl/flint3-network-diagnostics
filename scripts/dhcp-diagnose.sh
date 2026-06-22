#!/usr/bin/env bash
# DHCP troubleshooting from a working client on the LAN
set -euo pipefail

echo "=== DHCP diagnostics ==="
echo ""

echo "1. Your Mac interfaces:"
ifconfig | grep -E "^[a-z]|inet " | grep -B1 "inet 192.168" || ifconfig | grep -E "^en|inet " | head -20

echo ""
echo "2. Router / gateway:"
GW=$(route -n get default 2>/dev/null | awk '/gateway:/{print $2}' || echo "192.168.8.1")
echo "   Gateway: $GW"
ping -c 1 -t 2 "$GW" >/dev/null 2>&1 && echo "   Gateway: reachable" || echo "   Gateway: NOT reachable"

echo ""
echo "3. Your DHCP lease (macOS):"
ipconfig getpacket en0 2>/dev/null | head -20 || ipconfig getpacket en1 2>/dev/null | head -20 || echo "   (run on active interface)"

echo ""
echo "4. DNS servers macOS is using:"
scutil --dns 2>/dev/null | grep "nameserver\[0\]" | head -5

echo ""
echo "5. Conflicts on common static IPs:"
for ip in 192.168.8.1 192.168.8.2; do
  ping -c 1 -t 1 "$ip" >/dev/null 2>&1 && echo "   $ip in use" || echo "   $ip no reply"
done

echo ""
echo "6. ARP table (devices seen on LAN):"
arp -a 2>/dev/null | grep "192.168.8" | head -15

echo ""
echo "=== If ONE device has no IP ==="
echo "  • Mac mini (Technitium): must be STATIC 192.168.8.2 — NOT DHCP"
echo "  • Other devices: forget WiFi → rejoin → Renew DHCP"
echo "  • Router UI: NETWORK → LAN → DHCP Server ON, range 100-249"
echo "  • Router UI: CLIENTS → check if device blocked"
echo "  • Reboot router (unplug 30s)"
