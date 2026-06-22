# Flint 3 Diagnostic Examples

## Example 1: Slow DNS, fast pings

**Symptoms:** Gateway 2 ms, WAN 18 ms, but pages load slowly. DNS lookup 350 ms.

**Diagnosis:**
```bash
./scripts/diagnose.sh
# dns_lookup_ms=350, adguard_enabled=true
```

**Fix:**
```bash
./scripts/fix-common.sh --apply
# → sets upstream DNS to 1.1.1.1, optionally disables AdGuard for test
./scripts/diagnose.sh --verify
# dns_lookup_ms=12
```

## Example 2: WiFi jitter

**Symptoms:** Gateway 25 ms on WiFi, 2 ms on Ethernet. Channel 6 crowded.

**Diagnosis:**
```bash
./scripts/diagnose.sh
# wifi_channel=6, neighbors_on_channel=8
```

**Fix:** Set 5 GHz to channel 44 (fixed), move client to 5 GHz SSID. Re-test WiFi RTT <8 ms.

## Example 3: Router CPU saturated

**Symptoms:** Intermittent drops, RPC shows CPU 95%, VPN client active.

**Fix:** Disconnect VPN client for test via UI or RPC. CPU drops to 15%, latency stabilizes. Recommend split-tunnel or hardware offload.

## Example 4: WAN link errors

**Symptoms:** WAN ping loss 5%, `network get_status` shows errors on eth1.

**Fix:**
```bash
./scripts/glinet-rpc.sh network reconnect_wan   # if method available
# or UI: INTERNET → Release/Renew
# check cable, modem reboot
```

## Agent invocation

User: "My Flint 3 at 192.168.8.1 is laggy, run full diagnostics and fix it."

Agent steps:
1. Read this skill
2. Confirm `GLINET_PASSWORD` or ask once
3. Run `diagnose.sh` with network permissions
4. Analyze report, explain findings
5. Run `fix-common.sh` (dry-run), show planned actions
6. After user OK: `fix-common.sh --apply`
7. Run `diagnose.sh --verify`
8. Deliver report from template in SKILL.md
