#!/usr/bin/env python3
"""Apply Flint 3 channel plan: 2G ch1, 5G ch157/80MHz, 6G ch101/160MHz, MLO off."""
import os
import subprocess
import sys
import time

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
SKILL_DIR = os.path.dirname(SCRIPT_DIR)
DRY_RUN = "--dry-run" in sys.argv

PLAN = {
    "2G": {"channel": 1, "htmode": "20"},
    "5G": {"channel": int(os.environ.get("WIFI_5G_CHANNEL", "157")), "htmode": "80"},
    "6G": {"channel": int(os.environ.get("WIFI_6G_CHANNEL", "101")), "htmode": "160"},
}


def load_config_env():
    cfg = os.path.join(SKILL_DIR, "config.local.sh")
    if not os.path.isfile(cfg):
        return
    out = subprocess.run(
        ["bash", "-c", f"source '{cfg}' && env -0"],
        capture_output=True,
        check=True,
    )
    for item in out.stdout.split(b"\0"):
        if b"=" in item:
            k, _, v = item.partition(b"=")
            os.environ.setdefault(k.decode(), v.decode())


def import_login():
    sys.path.insert(0, SCRIPT_DIR)
    from glinet_login import call, login

    return call, login


def ok(resp):
    return isinstance(resp, dict) and "error" not in resp and resp.get("result") is not None


def err(resp):
    if not isinstance(resp, dict):
        return str(resp)
    e = resp.get("error")
    if isinstance(e, dict):
        return e.get("message", str(e))
    return str(resp)


def res_list(payload):
    if not payload:
        return []
    items = payload.get("res", payload)
    return items if isinstance(items, list) else []


def disable_mlo(call, sid):
    mlo = call(sid, "wifi", "get_mlo_config", {})
    if not ok(mlo):
        print(f"  MLO read failed: {err(mlo)}")
        return False
    ifaces = (mlo.get("result") or {}).get("res", {}).get("ifaces", [])
    changed = False
    for iface in ifaces:
        name = iface.get("name")
        if not iface.get("mlo_enable"):
            print(f"  MLO {name}: already off")
            continue
        if DRY_RUN:
            print(f"  MLO {name}: would disable")
            changed = True
            continue
        r = call(sid, "wifi", "set_mlo_config", {"name": name, "mlo_enable": False})
        if ok(r):
            print(f"  MLO {name}: disabled")
            changed = True
        else:
            print(f"  MLO {name}: {err(r)}", file=sys.stderr)
    return changed


def apply_band(call, sid, band_cfg):
    band = str(band_cfg.get("band", "")).upper()
    target = PLAN.get(band)
    if not target:
        return False

    device = band_cfg.get("device")
    cur_ch = band_cfg.get("channel")
    cur_ht = str(band_cfg.get("htmode", ""))
    want_ch = target["channel"]
    want_ht = str(target["htmode"])

    print(f"\n{band} ({device}): ch {cur_ch}→{want_ch}, htmode {cur_ht}→{want_ht}")
    if cur_ch == want_ch and cur_ht == want_ht:
        print("  already matches plan")
        return False

    patch = {
        "device": device,
        "channel": want_ch,
        "htmode": want_ht,
        "hwmode": band_cfg.get("hwmode"),
    }
    patch = {k: v for k, v in patch.items() if v is not None}

    if DRY_RUN:
        print(f"  would set_config {patch}")
        return True

    r = call(sid, "wifi", "set_config", patch)
    if ok(r):
        print("  set_config OK (WiFi may reload ~30s)")
        time.sleep(8)
        return True

    print(f"  set_config failed: {err(r)}", file=sys.stderr)
    return False


def main():
    load_config_env()
    call, login = import_login()

    print("=== Flint 3 channel plan ===")
    for band, vals in PLAN.items():
        print(f"  {band}: ch {vals['channel']}, {vals['htmode']} MHz")
    print(f"  Mode: {'dry-run' if DRY_RUN else 'apply'}\n")

    sid = login()
    print("Router RPC login OK\n")

    dns = call(sid, "dns", "get_config", {})
    if ok(dns):
        ml = (dns.get("result") or {}).get("manual_list", [])
        print(f"DNS manual_list: {ml}")
        if ml != ["192.168.8.2", "149.112.112.112"]:
            print("  WARN: expected ['192.168.8.2', '149.112.112.112']")

    print("\n--- MLO ---")
    disable_mlo(call, sid)

    cfg = call(sid, "wifi", "get_config", {})
    if not ok(cfg):
        print(f"get_config failed: {err(cfg)}", file=sys.stderr)
        sys.exit(1)

    print("\n--- Bands ---")
    changed = False
    for band_cfg in res_list(cfg.get("result")):
        changed |= apply_band(call, sid, band_cfg)
        call(sid, "wifi", "set_txpower", {"device": band_cfg.get("device"), "txpower": "Max"})

    status = call(sid, "wifi", "get_status", {})
    if ok(status):
        print("\n=== Status ===")
        for w in res_list(status.get("result")):
            print(f"  {w.get('band')} {w.get('name')}: ch {w.get('channel')}")

    if DRY_RUN:
        print("\nDry-run done. Re-run without --dry-run to apply.")
    elif changed:
        print("\nDone. Rejoin KDMesh1512-5G on devices, then run wifi-stability-test.sh")
    else:
        print("\nNo changes needed.")


if __name__ == "__main__":
    main()
