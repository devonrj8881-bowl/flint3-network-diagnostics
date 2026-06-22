# WiFi throughput — GL-BE9300 / KDMesh1512

Your MacBook connects to **KDMesh1512-MLO** at **20 MHz** (~286 Mbps). MLO (Multi-Link Operation) often uses narrower links per band. For maximum throughput, use the dedicated **5 GHz SSID** at **80 MHz**.

## Automated (after RPC login works)

```bash
cd ~/.cursor/skills/flint3-network-diagnostics
./scripts/setup-glinet.sh                   # once — RPC login deps (passlib)
./scripts/wifi-fix-stability.sh --dry-run     # preview: disable MLO, TX high, 5G 80MHz
./scripts/wifi-fix-stability.sh             # apply (WiFi drops ~60s during reload)
./scripts/wifi-stability-test.sh              # verify after reconnecting to -5G
```

If login fails with **Access denied**, wait out the rate limit (~10 min) then retry.

## Manual — GL.iNet UI (https://192.168.8.1)

1. Log in (password only on GL-BE9300).
2. **WIRELESS** → **5 GHz** (or **KDMesh1512-5G**, not MLO).
3. Set:
   - **Bandwidth / HT mode:** `80 MHz` or `HE80`
   - **Channel:** `149` (you already have strong signal there) or **Auto**
   - **TX power:** High
4. **Apply** → **Channel Optimization** (optional).
5. On MacBook: join **KDMesh1512-5G** (not `-MLO` or `-2.4`).

## Verify on MacBook

```bash
system_profiler SPAirPortDataType | grep -E 'Current Network|Channel|Transmit Rate'
```

Target: **Channel 149 (5GHz, 80MHz)** and **Transmit Rate 600+ Mbps** (depends on client).

## MLO vs 5G-only

| SSID | Typical width | Use case |
|------|---------------|----------|
| KDMesh1512-MLO | 20 MHz per link | Roaming, multi-band |
| KDMesh1512-5G | 80 MHz | Max speed (recommended for MacBook) |
| KDMesh1512-2.4 | 40 MHz | Range, IoT |

Keep using **5G** for your MacBook; leave 2.4G for IoT devices.

## Stability — test all SSIDs

Disconnects on **MLO and 5G** usually share one router-side cause (narrow channel width, mesh roam, or band steering), not a client-only issue.

```bash
cd ~/.cursor/skills/flint3-network-diagnostics
mkdir -p /tmp/flint3-wifi-all
# Join KDMesh1512-MLO, then:
./scripts/wifi-stability-test.sh --report-dir /tmp/flint3-wifi-all
# Repeat after joining KDMesh1512-5G, -2.4, -IOT
```

Compare **gateway stddev/max** and **packet loss** across SSIDs. Stable target: loss 0%, gateway stddev under 5 ms, max under 20 ms.

### Known mesh scan (all KDMesh at 20 MHz on 5 GHz)

| SSID | Channel | Width | Notes |
|------|---------|-------|-------|
| KDMesh1512-MLO | 149 | **20 MHz** | MLO — often jittery |
| KDMesh1512-5G | 157 | **40 MHz** | Stable for MacBook (HE40, 11axa, WPA2) |
| KDMesh1512-2.4 | 1 | 20 MHz | Range band |
| KDMesh1512-IOT | 1 | 20 MHz | IoT isolation |

**MacBook 5G drops:** If router logs show `excessive retries`, set 5G to **ch 157, HT40, 11axa, WPA2-only** — see [README.md](README.md).

### Router UI fixes for disconnects

1. **WIRELESS → 5 GHz (KDMesh1512-5G):** 80 MHz, channel 149, TX High.
2. **MLO:** disable temporarily if drops continue on 5G-only.
3. **Mesh / band steering:** disable aggressive steering while testing.
4. **802.11r fast transition:** try off if roaming glitches.
5. **DHCP DNS:** 192.168.8.2 + 1.1.1.1; gateway 192.168.8.1.
6. Mac mini (Technitium) **never sleep** on power — DNS-only .2 causes “no internet” when asleep.

### Neighbor congestion

Many nearby 5 GHz networks on channels 36–161. Channel **149** is reasonable if signal is strong (-40 dBm). If drops persist after 80 MHz, try **Auto channel** or **153/157** after a site survey in the router UI.
