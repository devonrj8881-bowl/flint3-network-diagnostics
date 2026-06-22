#!/usr/bin/env python3
"""Flint 3 (GL-BE9300): disable MLO, set TX Max, tune 5GHz for stability."""
import json
import os
import subprocess
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
SKILL_DIR = os.path.dirname(SCRIPT_DIR)

DRY_RUN = "--dry-run" in sys.argv
KEEP_MLO = "--keep-mlo" in sys.argv
CHANNEL = int(os.environ.get("WIFI_5G_CHANNEL", "149"))
# API htmode values are "80", "40", "20", "auto" — not HE80
HTMODE = os.environ.get("WIFI_HTMODE", "80").replace("HE", "").replace("VHT", "")
TX_POWER = os.environ.get("WIFI_TX_POWER", "Max")
if TX_POWER.lower() == "high":
    TX_POWER = "High"
elif TX_POWER.lower() == "max":
    TX_POWER = "Max"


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


def call_or_none(call, sid, module, method, args):
    r = call(sid, module, method, args)
    if ok(r):
        return r["result"]
    print(f"  skip {module}.{method}: {err(r)}", file=sys.stderr)
    return None


def res_list(payload):
    if not payload:
        return []
    items = payload.get("res", payload)
    return items if isinstance(items, list) else []


def mlo_ifaces(mlo_cfg):
    if not isinstance(mlo_cfg, dict):
        return []
    res = mlo_cfg.get("res", mlo_cfg)
    if isinstance(res, dict):
        return res.get("ifaces", []) or []
    if isinstance(res, list):
        return res
    return []


def disable_mlo(call, sid):
    mlo_cfg = call_or_none(call, sid, "wifi", "get_mlo_config", {})
    ifaces = mlo_ifaces(mlo_cfg)
    if not ifaces:
        print("  MLO: none configured or already off")
        return False

    changed = False
    for iface in ifaces:
        name = iface.get("name")
        enabled = iface.get("mlo_enable", False)
        ssid = iface.get("ssid", name)
        label = f"{name} ({ssid})"
        if not enabled:
            print(f"  MLO {label}: already disabled")
            continue
        if DRY_RUN:
            print(f"  MLO {label}: would disable")
            changed = True
            continue
        r = call(sid, "wifi", "set_mlo_config", {"name": name, "mlo_enable": False})
        if ok(r):
            print(f"  MLO {label}: disabled")
            changed = True
        else:
            print(f"  MLO {label}: failed — {err(r)}", file=sys.stderr)
    return changed


def apply_radio_settings(call, sid, config):
    bands = res_list(config)
    if not bands:
        print("  WiFi: get_config returned no bands")
        return False

    changed = False
    for band_cfg in bands:
        device = band_cfg.get("device")
        band = str(band_cfg.get("band", "")).upper()
        if not device:
            continue

        cur_tx = band_cfg.get("txpower", "?")
        cur_ch = band_cfg.get("channel")
        cur_ht = band_cfg.get("htmode")

        print(f"\n  {band} ({device}): tx={cur_tx} ch={cur_ch} htmode={cur_ht}")

        # TX power — dedicated API (device must be wifi0/wifi1/wifi2)
        if cur_tx != TX_POWER:
            patch = {"device": device, "txpower": TX_POWER}
            print(f"    set_txpower → {TX_POWER}")
            if not DRY_RUN:
                r = call(sid, "wifi", "set_txpower", patch)
                if ok(r):
                    print(f"    TX OK")
                    changed = True
                else:
                    print(f"    TX failed — {err(r)}", file=sys.stderr)
            else:
                changed = True
        else:
            print(f"    TX already {TX_POWER}")

        # 5 GHz channel + width
        if band == "5G":
            need_ch = cur_ch != CHANNEL
            need_ht = str(cur_ht) != str(HTMODE)
            if need_ch or need_ht:
                patch = {"device": device}
                if need_ch:
                    patch["channel"] = CHANNEL
                if need_ht:
                    patch["htmode"] = HTMODE
                print(f"    set_config → {patch}")
                if not DRY_RUN:
                    r = call(sid, "wifi", "set_config", patch)
                    if ok(r):
                        print(f"    5G OK")
                        changed = True
                    else:
                        print(f"    5G failed — {err(r)}", file=sys.stderr)
                else:
                    changed = True
            else:
                print(f"    5G already ch {CHANNEL} / {HTMODE} MHz")

    return changed


def main():
    load_config_env()
    call, login = import_login()

    print("=== Flint 3 WiFi stability fix ===")
    print(f"  MLO: {'keep' if KEEP_MLO else 'disable'}")
    print(f"  5GHz: {HTMODE} MHz ch {CHANNEL}, TX {TX_POWER}")
    print(f"  Mode: {'dry-run' if DRY_RUN else 'apply'}\n")

    try:
        sid = login()
    except RuntimeError as e:
        print(f"Login failed: {e}", file=sys.stderr)
        print("\nWait out RPC rate limit (~10 min) or verify GLINET_PASSWORD in config.local.sh")
        sys.exit(1)

    print("Router RPC login OK\n")

    status = call_or_none(call, sid, "wifi", "get_status", {})
    if status:
        print("Radio status:")
        for w in res_list(status):
            print(
                f"  {w.get('name', '?'):6} band={w.get('band', '?'):3} "
                f"ch={w.get('channel', '?')} state={w.get('state', '?')}"
            )

    config = call_or_none(call, sid, "wifi", "get_config", {})
    if config:
        print("\nConfigured SSIDs:")
        for band_cfg in res_list(config):
            for iface in band_cfg.get("ifaces", []):
                if iface.get("enabled") and not iface.get("guest"):
                    print(f"  {band_cfg.get('band', '?')} → {iface.get('ssid', '?')}")

    mlo_cfg = call_or_none(call, sid, "wifi", "get_mlo_config", {})
    if mlo_cfg:
        print("\nMLO:")
        for iface in mlo_ifaces(mlo_cfg):
            print(
                f"  {iface.get('name')}: enable={iface.get('mlo_enable')} "
                f"ssid={iface.get('ssid')}"
            )

    print("\nBand steering: no separate RPC on single-AP Flint 3.")
    print("  MLO off + use KDMesh1512-5G (not -MLO).\n")

    changed = False
    if not KEEP_MLO:
        print("--- Disable MLO ---")
        changed |= disable_mlo(call, sid)

    print("\n--- TX power / 5GHz ---")
    changed |= apply_radio_settings(call, sid, config or {})

    if DRY_RUN:
        print("\nDry-run complete. Re-run without --dry-run to apply.")
        return

    if changed:
        print("\nDone. Wait ~30s if WiFi flapped, then join KDMesh1512-5G.")
        print("Verify:")
        print("  ~/.cursor/skills/flint3-network-diagnostics/scripts/wifi-stability-test.sh")
    else:
        print("\nNo changes needed — settings already match target.")


if __name__ == "__main__":
    main()
