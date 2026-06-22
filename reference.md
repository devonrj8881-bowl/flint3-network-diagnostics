# Flint 3 / GL.iNet JSON-RPC Reference

Router: **GL-MT6000 (Flint 3)** · Default IP: **192.168.8.1** · Endpoint: **https://192.168.8.1/rpc**

## Authentication flow

1. `challenge` with username → returns `alg`, `salt`, `nonce`
2. Hash password: `cipher = hash_alg(password, salt)` where alg is MD5(1), SHA256(5), or SHA512(6)
3. Login hash: `MD5(username:cipher:nonce)`
4. `login` with hash → returns `sid` (session ID)
5. All calls: `method: call`, `params: [sid, module, method, args]`

Use `scripts/glinet-rpc.sh` — it handles this automatically.

## Common RPC modules

| Module | Methods | Purpose |
|--------|---------|---------|
| `system` | `get_status`, `reboot` | CPU, RAM, uptime, temp |
| `network` | `get_status`, `set_config` | WAN/LAN interfaces |
| `wifi` | `get_status`, `set_config` | SSID, channel, clients |
| `adguardhome` | `get_config`, `set_config` | DNS filtering |
| `clients` | `get_list` | Connected devices |
| `vpn-client` | `get_status` | Active VPN load |
| `upgrade` | `check`, `start` | Firmware |

## Example calls

```bash
SID=$(./scripts/glinet-rpc.sh _get_sid)  # internal helper

# System status
curl -sk "https://192.168.8.1/rpc" -H 'Content-Type: application/json' \
  -d "{\"jsonrpc\":\"2.0\",\"method\":\"call\",\"params\":[\"$SID\",\"system\",\"get_status\",{}],\"id\":1}"

# Reboot (confirm with user first)
curl -sk "https://192.168.8.1/rpc" -H 'Content-Type: application/json' \
  -d "{\"jsonrpc\":\"2.0\",\"method\":\"call\",\"params\":[\"$SID\",\"system\",\"reboot\",{}],\"id\":1}"
```

## SSH local RPC (no sid)

When logged in as root via SSH:

```bash
curl -H 'glinet: 1' -sk http://127.0.0.1/rpc \
  -d '{"jsonrpc":"2.0","method":"call","params":["","system","get_status",{}]}'
```

## OpenWrt / ubus (SSH)

Flint 3 runs OpenWrt under the GL.iNet UI:

```bash
ubus call system info          # load, memory
ubus call network.device status '{"name":"eth0"}'
ubus call network.interface.wan status
iw dev wlan0 survey dump       # channel survey (if supported)
cat /proc/net/dev              # interface counters
ethtool eth0 2>/dev/null       # link speed/errors
```

## WiFi channel guidance (US)

| Band | Preferred channels | Width |
|------|-------------------|-------|
| 2.4 GHz | 1, 6, 11 (non-overlapping) | 20 MHz |
| 5 GHz | 36, 44, 149 | 40 or 80 MHz |

Use `airport -s` on Mac to scan neighbor APs before picking a fixed channel.

## MTU reference

| Connection | MTU |
|------------|-----|
| Ethernet DHCP | 1500 |
| PPPoE | 1492 |
| WireGuard overlay | 1420 typical |

Test: `ping -D -s 1472 1.1.1.1` (1472 + 28 = 1500)

## DNS upstream options

| Provider | Primary | Secondary |
|----------|---------|-----------|
| Cloudflare | 1.1.1.1 | 1.0.0.1 |
| Google | 8.8.8.8 | 8.8.4.4 |
| Quad9 | 9.9.9.9 | 149.112.112.112 |

If AdGuard Home is enabled, set upstream in AdGuard → Settings → DNS settings.

## Bufferbloat

If latency spikes when uploading/downloading:

1. Enable **SQM** (if available under NETWORK → Network Mode / QoS)
2. Set rate to ~95% of measured speed
3. Use `cake` or `fq_codel` qdisc

Quick test from Mac: run a speed test while pinging gateway — RTT should stay <2× baseline.
