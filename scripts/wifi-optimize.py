#!/usr/bin/env python3
"""Optimize GL.iNet / mesh 5GHz: 80MHz width, channel 149, reload WiFi."""
import json
import os
import subprocess
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
SKILL_DIR = os.path.dirname(SCRIPT_DIR)
DRY_RUN = "--dry-run" in sys.argv
CHANNEL = int(os.environ.get("WIFI_5G_CHANNEL", "149"))
HTMODE = os.environ.get("WIFI_HTMODE", "HE80")


def py():
    venv = os.path.join(SKILL_DIR, ".venv", "bin", "python3")
    return venv if os.path.isfile(venv) else sys.executable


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


def find_5g_wifi(status):
    """Return (module_hint, patch_dict) from get_status response."""
    if not isinstance(status, dict):
        return None

    # GL.iNet 4.x common shapes
    if "wifi" in status and isinstance(status["wifi"], list):
        for w in status["wifi"]:
            band = str(w.get("band", w.get("iface", ""))).lower()
            if "5" in band or w.get("device") in ("radio1", "rax0", "wifi1"):
                return patch_for_iface(w)
    if "radios" in status:
        for r in status["radios"]:
            if str(r.get("band", "")).startswith("5") or r.get("device") == "radio1":
                return patch_for_radio(r)
    if "interfaces" in status:
        for i in status["interfaces"]:
            if "5" in str(i.get("band", "")).lower():
                return patch_for_iface(i)

    # Mesh / MLO — set underlying 5G radio
    return {
        "device": "radio1",
        "band": "5g",
        "htmode": HTMODE,
        "channel": str(CHANNEL),
        "bandwidth": "80",
        "enabled": True,
    }


def patch_for_radio(r):
    return {
        "device": r.get("device", "radio1"),
        "band": r.get("band", "5g"),
        "htmode": HTMODE,
        "channel": str(CHANNEL),
        "bandwidth": "80",
        "enabled": r.get("enabled", True),
    }


def patch_for_iface(w):
    p = {
        "device": w.get("device", "radio1"),
        "htmode": HTMODE,
        "channel": str(CHANNEL),
        "bandwidth": "80",
        "enabled": w.get("enabled", True),
    }
    if w.get("ssid"):
        p["ssid"] = w["ssid"]
    if w.get("iface"):
        p["iface"] = w["iface"]
    return p


def try_set(call, sid, patch):
    errors = []
    for mod, method in [
        ("wifi", "set_config"),
        ("wireless", "set_config"),
        ("mlo", "set_config"),
    ]:
        r = call(sid, mod, method, patch)
        if r.get("error"):
            errors.append(f"{mod}.{method}: {r['error']}")
            continue
        for rm, rmethod in [("wifi", "reload"), ("wifi", "restart"), ("wireless", "reload")]:
            try:
                call(sid, rm, rmethod, {})
            except Exception:
                pass
        return mod, method, r
    raise RuntimeError("; ".join(errors) or "no wifi API")


def main():
    load_config_env()
    call, login = import_login()

    sid = login()
    print("Router RPC login OK")

    status = None
    for mod in ("wifi", "wireless", "mlo"):
        r = call(sid, mod, "get_status", {})
        if r.get("result"):
            status = r["result"]
            print(f"Using module: {mod}")
            break

    if status:
        print(json.dumps(status, indent=2)[:4000])

    patch = find_5g_wifi(status or {})
    print("\nPlanned 5GHz patch:")
    print(json.dumps(patch, indent=2))
    print(f"\nNote: KDMesh1512-MLO may cap at 20MHz per link. For max speed, also use KDMesh1512-5G SSID.")

    if DRY_RUN:
        print("\nDry-run. Re-run without --dry-run to apply.")
        return

    mod, method, resp = try_set(call, sid, patch)
    print(f"\nApplied via {mod}.{method}")
    print(json.dumps(resp, indent=2)[:500])
    print("\nReconnect to 5GHz (prefer KDMesh1512-5G). Verify:")
    print("  system_profiler SPAirPortDataType | grep -E 'Channel|Transmit Rate'")


if __name__ == "__main__":
    main()
