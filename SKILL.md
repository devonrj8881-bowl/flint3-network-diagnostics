---
name: flint3-network-diagnostics
description: >-
  Runs full network diagnostics and safe latency fixes for GL.iNet Flint 3 at
  192.168.8.1 with Technitium DNS as primary resolver — ping/traceroute,
  Technitium cold/warm cache tests, JSON-RPC health, WiFi/WAN tuning without
  replacing Technitium. Use for Flint 3, GL.iNet, Technitium DNS, 192.168.8.1,
  router latency, or home network DNS performance.
---

# Flint 3 Network Diagnostics

Full diagnostic and fix workflow for **GL.iNet Flint 3** (GL-MT6000) at `192.168.8.1`.

**DNS policy:** **Technitium DNS Server** is the primary LAN resolver — never replace client DNS with public resolvers (1.1.1.1/8.8.8.8). Optimize the Technitium → upstream chain and remove double-hops (AdGuard DNS).

Configure in `config.local.sh`:
```bash
export TECHNITIUM_DNS_HOST='192.168.8.2'   # Mac mini
export TECHNITIUM_WEB_PORT='5380'
```

Human-readable docs: [README.md](README.md) (channel plan, Mac 5G fixes, SSH UCI).

See [reference-technitium.md](reference-technitium.md) for Technitium UI tuning.

## Prerequisites

- Mac must be on the Flint 3 LAN (WiFi or Ethernet).
- Credentials load automatically from `config.local.sh` (create from `config.local.example.sh`, `chmod 600`). Or export manually:

```bash
export GLINET_PASSWORD='your-actual-admin-password'  # router web UI login
```

Never commit `config.local.sh`. If RPC login fails with "over limit", wait ~10 minutes.

## Quick start

**Manual health check (recommended):**

```bash
bash ~/Projects/network-check.sh           # ~30s: Wi‑Fi, ping, DNS, Cursor domain, router SSH
bash ~/Projects/network-check.sh --full    # + 60s stability + diagnose.sh
bash ~/Projects/network-dns-watch.sh       # continuous DNS monitor
```

Full pipeline from the skill directory:

```bash
cd ~/.cursor/skills/flint3-network-diagnostics
./scripts/diagnose.sh          # baseline + router health → report in /tmp/flint3-diag-*/
./scripts/fix-common.sh        # safe fixes from findings (dry-run by default)
./scripts/fix-common.sh --apply # apply fixes after user confirms
./scripts/diagnose.sh --verify  # re-test after fixes
```

```bash
cd ~/.cursor/skills/flint3-network-diagnostics
./scripts/health-check.sh                   # manual health check (see ~/Projects/network-check.sh)
./scripts/technitium-optimize.sh            # Technitium DNS tuning
./scripts/setup-glinet.sh                   # once — RPC login deps (passlib)
./scripts/wifi-fix-stability.sh --dry-run   # disable MLO, TX high, 5G tune
./scripts/wifi-fix-stability.sh             # apply stability fixes via RPC
./scripts/wifi-optimize.sh                  # 5GHz 80MHz only (legacy)
./scripts/wifi-stability-test.sh            # per-SSID jitter test (join each network first)
./scripts/glinet-rpc.sh system get_status   # verify router RPC
```

Always request **full network permissions** when running shell diagnostics (ping, curl to LAN, traceroute).

## Workflow checklist

Copy and track:

```
- [ ] Phase 1: Client baseline (diagnose.sh)
- [ ] Phase 2: Router health via RPC (diagnose.sh --router)
- [ ] Phase 3: Analyze report; classify root cause
- [ ] Phase 4: Propose fixes; get confirmation for destructive actions
- [ ] Phase 5: Apply fixes (fix-common.sh --apply)
- [ ] Phase 6: Verify improvement (diagnose.sh --verify)
- [ ] Phase 7: Deliver summary report to user
```

## Phase 1 — Client baseline

`diagnose.sh` collects:

| Check | What it reveals |
|-------|-----------------|
| Gateway ping (192.168.8.1) | LAN/WiFi stability |
| WAN ping (1.1.1.1, 8.8.8.8) | ISP/upstream latency |
| DNS resolution timing | System resolver vs Technitium direct |
| Technitium cold/warm | Cache miss vs hit latency |
| Traceroute | Routing hops, local vs WAN delay |
| MTU probe | Fragmentation / VPN issues |
| macOS WiFi (airport -I) | Signal, channel, PHY rate |
| Active DNS servers | Misconfigured resolver |
| mtr (if installed) | Loss + jitter per hop |

**Thresholds (macOS, wired reference):**

| Metric | Good | Investigate | Bad |
|--------|------|-------------|-----|
| Gateway RTT | <5 ms | 5–15 ms | >15 ms or loss |
| WAN RTT | <30 ms | 30–80 ms | >80 ms or loss |
| DNS (Technitium warm) | <20 ms | 20–50 ms | >50 ms |
| DNS (Technitium cold) | <100 ms | 100–200 ms | >200 ms → tune upstream |
| Gateway loss | 0% | 1–2% | >2% |

WiFi adds 2–10 ms RTT and more jitter — compare Ethernet if possible.

## Phase 2 — Router health (JSON-RPC)

Flint 3 firmware 4.x exposes JSON-RPC at `https://192.168.8.1/rpc`.

Use `scripts/glinet-rpc.sh` — it handles login automatically.

**zsh note:** Quote URLs with `?` — e.g. `curl -s 'http://192.168.8.1/rpc'`

```bash
./scripts/glinet-rpc.sh system get_status
./scripts/glinet-rpc.sh network get_status
./scripts/glinet-rpc.sh wifi get_status
./scripts/glinet-rpc.sh adguardhome get_config
```

Key signals from `system get_status`:

- **CPU >80% sustained** → AdGuard, VPN, or too many clients
- **Memory >85%** → reboot candidate
- **High temperature** → placement/thermal throttle
- **WAN down or high error counters** → cable/ISP/modem issue

For RPC method details, see [reference.md](reference.md).

## Phase 3 — Root cause classification

| Symptom pattern | Likely cause | Fix path |
|-----------------|--------------|----------|
| High gateway RTT + WiFi | Weak signal, congested channel, band steering | WiFi channel fix, 5 GHz, reposition |
| High gateway RTT + Ethernet | Router CPU/load or LAN issue | Check RPC status, reboot, disable VPN/AdGuard test |
| Normal gateway, high WAN | ISP or upstream | Traceroute, modem reboot, contact ISP |
| Normal gateway, slow system DNS, fast Technitium | AdGuard/double-hop or wrong client DNS | Disable AdGuard DNS; DHCP → Technitium only |
| Technitium cold slow, warm fast | Slow upstream on cache miss | Technitium UI: DoH upstream + prefetch |
| Both Technitium cold and warm slow | Technitium overload or bad config | Check Technitium logs, blocklists, CPU |
| Spiky latency under load | Bufferbloat | SQM/QoS, reduce concurrent uploads |
| MTU failures | VPN/PPPoE wrong MTU | Set WAN MTU 1492 (PPPoE) or 1500 |
| Intermittent drops | DHCP lease, WAN reconnect, overheating | WAN reconnect, firmware check, ventilation |

## Phase 4 — Safe fixes (fix-common.sh)

`fix-common.sh` applies **reversible, low-risk** changes based on the diagnostic report.

| Fix | When | Risk |
|-----|------|------|
| DHCP/DNS → Technitium IP | Clients not using Technitium | Low |
| Disable AdGuard DNS | Double-hop with Technitium | Low |
| Technitium upstream DoH | Cold queries >200ms | Low (Technitium UI only) |
| WAN reconnect | WAN errors | Low |

**Requires explicit user confirmation:**

- Firmware upgrade
- Factory reset
- Disabling VPN permanently
- Changing PPPoE credentials

Run dry-run first:

```bash
./scripts/fix-common.sh           # prints planned actions
./scripts/fix-common.sh --apply   # executes after user OK
```

## Phase 5 — Manual fixes (UI or RPC)

When scripts cannot auto-fix, guide the user through admin UI at `https://192.168.8.1`:

1. **INTERNET → Ethernet/WAN** — verify link, release/renew DHCP
2. **APPLICATIONS → AdGuard Home** — disable filter lists bloating queries; or bypass for testing
3. **WIRELESS → WiFi** — 5 GHz: 40/80 MHz width, fixed channel (36/44/149), WPA2/WPA3
4. **NETWORK → Multi-WAN** — disable unused failover if causing flaps
5. **SYSTEM → Upgrade** — check firmware if diagnostics show bugs/crashes
6. **VPN** — disconnect test if CPU high

## Phase 6 — Verification

After fixes:

```bash
./scripts/diagnose.sh --verify
```

Compare before/after in `/tmp/flint3-diag-*`. Report:

- Gateway/WAN RTT delta
- DNS timing delta
- Loss rate change
- Any remaining issues + next steps

## Output report template

Deliver results using this structure:

```markdown
# Flint 3 Network Diagnostic Report

## Summary
[One paragraph: overall health + primary issue + fix applied]

## Before → After
| Metric | Before | After |
|--------|--------|-------|
| Gateway RTT | X ms | Y ms |
| WAN RTT (1.1.1.1) | X ms | Y ms |
| DNS lookup | X ms | Y ms |
| Packet loss | X% | Y% |

## Findings
- [Finding with evidence]

## Actions taken
- [Action and result]

## Remaining recommendations
- [Manual follow-ups]
```

## SSH fallback

If RPC login fails but SSH works (`ssh root@192.168.8.1`):

```bash
# Local RPC without session (on router)
curl -H 'glinet: 1' -sk http://127.0.0.1/rpc \
  -d '{"jsonrpc":"2.0","method":"call","params":["","system","get_status",{}]}'

# OpenWrt diagnostics
ubus call network.interface.wan status
iwinfo
logread -e 'error\|warn' | tail -30
```

## Safety rules

1. Never log or commit router passwords.
2. Dry-run fixes before `--apply`.
3. Reboot only with user confirmation.
4. Document every change for rollback.
5. If not on LAN (cannot reach 192.168.8.1), stop and tell user to connect first.

## Additional resources

- RPC methods and login flow: [reference.md](reference.md)
- Technitium DNS tuning: [reference-technitium.md](reference-technitium.md)
- Example sessions: [examples.md](examples.md)
