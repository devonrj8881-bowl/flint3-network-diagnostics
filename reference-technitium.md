# Technitium DNS on Flint 3

Primary LAN DNS: **Technitium DNS Server** — do not replace with public resolvers on clients.

## Mac mini + Flint 3 layout

```
Internet → Flint 3 (192.168.8.1 gateway)
              ↓ DHCP hands out DNS = 192.168.8.2
         Mac mini (192.168.8.2) → Technitium :53
              ↓ DoH upstream
         Cloudflare / Quad9
```

| Device | IP | Role |
|--------|-----|------|
| Flint 3 | 192.168.8.1 | Gateway, DHCP server |
| Mac mini | 192.168.8.2 | Technitium DNS (always-on) |

## Mac mini static IP (System Settings → Network → Ethernet/WiFi → Details → TCP/IP)

| Field | Value |
|-------|-------|
| Configure IPv4 | **Manually** |
| IP Address | `192.168.8.2` |
| Subnet Mask | `255.255.255.0` |
| Router | `192.168.8.1` |
| DNS | `127.0.0.1` (Technitium runs on this Mac) |

Optional second DNS on Mac mini: leave blank, or `192.168.8.1` as fallback only.

## Flint 3 router settings (https://192.168.8.1)

**Yes — point DHCP DNS to the Mac mini**, not the router.

| Setting | Value |
|---------|-------|
| **NETWORK → DHCP → DNS Server 1** | `192.168.8.2` |
| **NETWORK → DHCP → DNS Server 2** | *(leave empty)* or `192.168.8.1` as emergency fallback |
| **INTERNET → DNS** (router's own DNS) | `192.168.8.2` |
| **APPLICATIONS → AdGuard Home** | Off (Technitium handles filtering) |

Do **not** set client DNS to `192.168.8.1` unless Technitium also runs on the router.

## Technitium on Mac mini

- Listen on **all interfaces** (`0.0.0.0:53`) or `192.168.8.2:53`
- Web UI: https://192.168.8.2:5380
- **macOS Firewall**: allow inbound UDP/TCP port 53 from local network
- Mac mini must stay **powered on** — if it sleeps, whole LAN loses DNS

## Verify

```bash
dig +stats @192.168.8.2 cloudflare.com A
# Renew DHCP on a client, then:
scutil --dns | grep 192.168.8.2
```


## Apply optimal settings (script)

```bash
./scripts/technitium-optimize.sh            # via Technitium API
./scripts/technitium-optimize.sh --dry-run  # preview only
```

**Profile applied** (blocklists preserved):

| Setting | Value | Why |
|---------|-------|-----|
| Forwarders | Cloudflare + Quad9 **DoH** | Fast, private upstream |
| `concurrentForwarding` | true | Query both, use fastest |
| `forwarderTimeout` | 1500 ms | Fail fast on slow upstream |
| `forwarderRetries` | 2 | Less wait on errors |
| `cacheMinimumRecordTtl` | 300 s | Keep hits in cache longer |
| `cacheMaximumRecordTtl` | 86400 s | Balance freshness vs speed |
| `cachePrefetchTrigger` | 9 | Prefetch before expiry |
| `serveStaleMaxWaitTime` | 0 ms | Instant stale answers |
| `saveCache` | true | Survive restarts |
| `enableUdpSocketPool` | true | Faster outbound UDP |
| `recursion` | LAN only | Security |
| `dnssecValidation` | true | Validate upstream |
| `logQueries` | false | Less disk I/O |

Credentials in `config.local.sh`: `TECHNITIUM_USER`, `TECHNITIUM_PASSWORD`.

## Technitium UI (manual tweaks)

| Setting | Recommendation |
|---------|----------------|
| **Settings → DNS Settings → Cache** | Enable; min TTL 300s, max 86400s |
| **Settings → DNS Settings → Prefetch** | Enable (faster repeat lookups) |
| **Settings → DNS Settings → Recursion** | Allow only for LAN subnets |
| **Settings → Forwarders / Upstream** | Cloudflare DoH `https://cloudflare-dns.com/dns-query` or Quad9 — **not** slow ISP DNS |
| **Blocking** | Keep blocklists in Technitium; disable AdGuard on router to avoid duplicate filtering |
| **Allow/block lists** | Prefer fewer large lists over many small ones (query latency) |

## Flint 3 router (GL.iNet UI)

| Setting | Value |
|---------|-------|
| **NETWORK → DNS** | Manual → `TECHNITIUM_DNS_HOST` (router uses Technitium too) |
| **NETWORK → DHCP → DNS** | Hand out `TECHNITIUM_DNS_HOST` to clients |
| **APPLICATIONS → AdGuard Home** | Disable **DNS** role if Technitium is authoritative (or disable entirely) |

## Diagnostic signals

| Pattern | Meaning | Fix |
|---------|---------|-----|
| Cold Technitium >200ms, warm <20ms | Slow upstream on cache miss | Faster DoH upstream in Technitium |
| Technitium fast, system DNS slow | Client not using Technitium | Fix DHCP DNS / macOS DNS |
| Technitium and system both slow | Technitium overloaded or bad upstream | Check Technitium logs, CPU on host |
| High gateway RTT only | WiFi/LAN issue | Not Technitium-specific |

## Health check

```bash
dig +stats @${TECHNITIUM_DNS_HOST} cloudflare.com A | grep "Query time"
curl -sk "https://${TECHNITIUM_DNS_HOST}:${TECHNITIUM_WEB_PORT}/" -o /dev/null -w "%{http_code}\n"
```
