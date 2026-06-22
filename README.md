# Flint 3 Home Network Toolkit

Diagnostics, channel tuning, and health checks for a **GL.iNet Flint 3** (GL-BE9300) home LAN with **Technitium DNS** on a Mac mini.

**Router:** `192.168.8.1` · **Technitium:** `192.168.8.2:5380` · **Subnet:** `192.168.8.0/24`

## Quick start

```bash
# One-time setup
cd ~/.cursor/skills/flint3-network-diagnostics
cp config.local.example.sh config.local.sh   # add router password, chmod 600
./scripts/setup-glinet.sh                    # Python venv + passlib for RPC login

# Manual health check (~30s) — from anywhere:
bash ~/Projects/network-check.sh

# Full check (+ 60s Wi‑Fi stability + RPC diagnose):
bash ~/Projects/network-check.sh --full

# Continuous Cursor DNS monitor (Ctrl+C to stop):
bash ~/Projects/network-dns-watch.sh
```

Reports are saved under `~/Projects/logs/network-check-*`.

## Recommended Flint 3 Wi‑Fi plan

Single router (no mesh). **Split SSIDs** — do not use MLO for Apple clients.

| SSID | Band | Channel | Width | Notes |
|------|------|---------|-------|-------|
| `KDMesh1512-2.4` | 2.4 GHz | **1** | 20 MHz | IoT, printers |
| `KDMesh1512-5G` | 5 GHz | **157** | **40 MHz** | **Main** — MacBook, iPhone, Apple TV |
| `KDMesh1512-6G` | 6 GHz | **101** | 160 MHz | Optional; join manually when near router |
| `KDMesh1512-IOT` | 2.4 GHz | 1 | 20 MHz | Isolated IoT VLAN |

### Global rules

| Setting | Value |
|---------|--------|
| MLO | **OFF** |
| Smart Connect / band steering | **OFF** |
| 5 GHz security | **WPA2 only** (`sae=0`) — WPA3 mixed breaks some MacBooks |
| 5 GHz radio mode | **Wi‑Fi 6** (`11axa`) — not Wi‑Fi 7 (`11bea`) for Apple laptops |
| DHCP DNS | `192.168.8.2` + `149.112.112.112` (Technitium + Quad9 backup) |
| Mac mini | **Ethernet** at `.2` — do not rely on Wi‑Fi for DNS host |

### Apple client notes

- **MacBook Air M2:** No 6 GHz radio — use **`KDMesh1512-5G` only** (not MLO, not 6G).
- **iPhone 17 Pro Max:** Wi‑Fi 7, max **160 MHz** on 6 GHz — default to **5G**; use 6G manually when close.
- On Mac/iPhone for home SSIDs: **Private Wi‑Fi Address → Off** reduces roam flaps on GL.iNet.

## Scripts

| Script | Purpose |
|--------|---------|
| `~/Projects/network-check.sh` | **Main entry** — Mac + router SSH + DNS + Cursor domain checks |
| `scripts/health-check.sh` | Implementation used by `network-check.sh` |
| `scripts/diagnose.sh` | Full baseline + JSON-RPC router health |
| `scripts/wifi-apply-channel-plan.py` | Apply 2G/5G/6G channel plan via RPC |
| `scripts/wifi-fix-stability.sh` | Disable MLO, tune 5G via RPC |
| `scripts/wifi-stability-test.sh` | 60s gateway ping jitter per SSID |
| `scripts/wifi-emergency-restore.sh` | RPC fallback when clients cannot join |
| `~/Projects/network-dns-watch.sh` | Log Technitium vs Cloudflare for `agent.api5.cursor.sh` |

## Applying router settings (SSH)

RPC `wifi.set_config` sometimes returns HTTP 500 on Flint 3; **SSH + UCI is reliable**:

```bash
ssh root@192.168.8.1

# 2.4 GHz
uci set wireless.wifi0.channel=1
uci set wireless.wifi0.htmode=HT20

# 5 GHz — stable for Apple (after excessive-retry kicks on 80 MHz / ch 161)
uci set wireless.wifi1.channel=157
uci set wireless.wifi1.htmode=HT40
uci set wireless.wifi1.hwmode=11axa
uci set wireless.wifi5g.sae=0
uci set wireless.wifi5g.wds=0

# 6 GHz
uci set wireless.wifi2.channel=101
uci set wireless.wifi2.htmode=HT160

# Stability
uci set mlo.mld0.disabled=1
uci set ssid-steering.global.enable=0

uci commit wireless
wifi reload   # ~60s outage on all bands
```

**5G-only restart** (less disruptive):

```bash
wifi down wifi1 && sleep 2 && wifi up wifi1
```

## Troubleshooting

### MacBook cannot stay on 5G

**Symptom:** Connects briefly, then drops; router log:

```text
station kicked out due to excessive retries
```

**Fix (in order):**

1. 5G → **WPA2 only**, **11axa**, channel **157**, **40 MHz** (see SSH block above).
2. Mac: Forget network, rejoin **`KDMesh1512-5G`**, disable Private Wi‑Fi Address.
3. Do not use **`KDMesh1512-MLO`** on MacBook.

### Cursor Agent / DNS failures

- Technitium must resolve `agent.api5.cursor.sh` (forward to **Quad9** if SERVFAIL).
- Dev MacBooks: Quad9 direct is OK; LAN DHCP should still hand out `.2` + Quad9.
- Cursor: enable **HTTP/1.1 compatibility mode** if Chat streams fail.

### Health check thresholds

| Metric | Good | Investigate |
|--------|------|-------------|
| Gateway loss | 0% | >2% |
| Gateway RTT | <5 ms | >15 ms |
| `agent.api5.cursor.sh` | resolves on Technitium + Quad9 | SERVFAIL / timeout |

## Security

- **`config.local.sh`** holds router passwords — **never commit** (listed in `.gitignore`).
- Copy from `config.local.example.sh` on each machine.

## Cursor skill

Installed as a Cursor agent skill at `~/.cursor/skills/flint3-network-diagnostics/`. See [SKILL.md](SKILL.md) for agent workflow.
