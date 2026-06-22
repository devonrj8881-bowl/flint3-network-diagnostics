#!/usr/bin/env python3
"""Apply optimal Technitium DNS settings for home LAN latency (preserves blocklists)."""
import json
import os
import sys
import urllib.parse
import urllib.request

HOST = os.environ.get("TECHNITIUM_DNS_HOST", "192.168.8.2")
PORT = os.environ.get("TECHNITIUM_WEB_PORT", "5380")
USER = os.environ.get("TECHNITIUM_USER", "admin")
PASSWORD = os.environ.get("TECHNITIUM_PASSWORD", "")
BASE = f"http://{HOST}:{PORT}"
DRY_RUN = "--dry-run" in sys.argv

# Optimal home-LAN profile: keep Technitium primary, fast cache, DoH upstream, LAN-only recursion
OPTIMAL = {
    "dnsServerLocalEndPoints": ["0.0.0.0:53", "[::]:53"],
    "webServiceLocalAddresses": ["0.0.0.0", "[::]"],
    "recursion": "AllowOnlyForPrivateNetworks",
    "dnssecValidation": True,
    "saveCache": True,
    "serveStale": True,
    "serveStaleTtl": 259200,
    "serveStaleAnswerTtl": 30,
    "serveStaleResetTtl": 30,
    "serveStaleMaxWaitTime": 0,
    "cacheMinimumRecordTtl": 300,
    "cacheMaximumRecordTtl": 86400,
    "cacheNegativeRecordTtl": 300,
    "cacheFailureRecordTtl": 30,
    "cachePrefetchEligibility": 2,
    "cachePrefetchTrigger": 9,
    "cachePrefetchSampleIntervalInMinutes": 5,
    "cachePrefetchSampleEligibilityHitsPerHour": 30,
    "forwarders": [
        "https://cloudflare-dns.com/dns-query",
        "https://dns.quad9.net/dns-query",
    ],
    "forwarderProtocol": "Https",
    "concurrentForwarding": True,
    "forwarderRetries": 2,
    "forwarderTimeout": 1500,
    "forwarderConcurrency": 2,
    "enableUdpSocketPool": True,
    "preferIPv6": False,
    "qnameMinimization": True,
    "randomizeName": True,
    "clientTimeout": 2000,
    "resolverTimeout": 1500,
    "resolverRetries": 2,
    "logQueries": False,
    "enableBlocking": True,
}


def api_get(path, token=None):
    req = urllib.request.Request(f"{BASE}{path}")
    if token:
        req.add_header("Authorization", f"Bearer {token}")
    with urllib.request.urlopen(req, timeout=15) as r:
        return json.loads(r.read().decode())


def api_post_json(path, data, token):
    body = json.dumps(data).encode()
    req = urllib.request.Request(
        f"{BASE}{path}",
        data=body,
        method="POST",
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read().decode())


def login():
    if not PASSWORD:
        print("Set TECHNITIUM_PASSWORD in config.local.sh", file=sys.stderr)
        sys.exit(1)
    q = urllib.parse.urlencode({"user": USER, "pass": PASSWORD})
    data = api_get(f"/api/user/login?{q}")
    if data.get("status") != "ok":
        print(f"Login failed: {data.get('errorMessage', data)}", file=sys.stderr)
        sys.exit(1)
    return data["token"]


def main():
    token = login()
    current = api_get("/api/settings/get", token).get("response", {})

    patch = {}
    for key, want in OPTIMAL.items():
        have = current.get(key)
        if have != want:
            patch[key] = want

    if not patch:
        print("Technitium already matches optimal profile — no changes needed.")
        return

    print("Planned Technitium optimizations:")
    for k, v in patch.items():
        if k == "blockListUrls":
            continue
        print(f"  {k}: {current.get(k)!r} → {v!r}")

    if DRY_RUN:
        print("\nDry-run only. Re-run without --dry-run to apply.")
        return

    result = api_post_json("/api/settings/set", patch, token)
    if result.get("status") not in ("ok", None) and "response" not in result:
        print(f"Apply failed: {result}", file=sys.stderr)
        sys.exit(1)

    print("\nApplied. Verifying DNS...")
    import subprocess
    r = subprocess.run(
        ["dig", "+stats", f"@{HOST}", "cloudflare.com", "A"],
        capture_output=True,
        text=True,
    )
    for line in r.stdout.splitlines():
        if "Query time" in line:
            print(f"  {line.strip()}")
            break
    print("Done. Run ./scripts/diagnose.sh to confirm.")


if __name__ == "__main__":
    main()
