#!/usr/bin/env python3
"""GL.iNet JSON-RPC login — passlib sha256_crypt rounds=5000 for alg 5."""
import hashlib
import json
import os
import ssl
import sys
import urllib.error
import urllib.request

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
VENV_SITE = os.path.join(os.path.dirname(SCRIPT_DIR), ".venv", "lib")
if os.path.isdir(VENV_SITE):
    for entry in os.listdir(VENV_SITE):
        if entry.startswith("python"):
            sys.path.insert(0, os.path.join(VENV_SITE, entry, "site-packages"))
            break

try:
    from passlib.hash import md5_crypt, sha256_crypt, sha512_crypt
except ImportError:
    print(
        "passlib required: python3 -m venv .venv && .venv/bin/pip install -r requirements.txt",
        file=sys.stderr,
    )
    sys.exit(1)

HOST = os.environ.get("GLINET_HOST", "192.168.8.1")
USER = os.environ.get("GLINET_USER", "root")
PASSWORD = os.environ.get("GLINET_PASSWORD", "")

# Load config.local.sh if password not in env
if not PASSWORD:
    _cfg = os.path.join(os.path.dirname(SCRIPT_DIR), "config.local.sh")
    if os.path.isfile(_cfg):
        import subprocess as _sp

        _out = _sp.run(
            ["bash", "-c", f"source '{_cfg}' && env -0"],
            capture_output=True,
            check=False,
        )
        for _item in _out.stdout.split(b"\0"):
            if b"=" in _item:
                _k, _, _v = _item.partition(b"=")
                os.environ.setdefault(_k.decode(), _v.decode())
        PASSWORD = os.environ.get("GLINET_PASSWORD", "")
URL = f"https://{HOST}/rpc"
CTX = ssl.create_default_context()
CTX.check_hostname = False
CTX.verify_mode = ssl.CERT_NONE


def rpc(data):
    req = urllib.request.Request(
        URL,
        json.dumps(data).encode(),
        {
            "Content-Type": "application/json",
            "glinet": "1",
            "Accept": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req, context=CTX, timeout=15) as r:
            return json.loads(r.read())
    except urllib.error.HTTPError as e:
        body = e.read().decode(errors="replace")
        try:
            return json.loads(body)
        except json.JSONDecodeError:
            return {"error": {"message": f"HTTP {e.code}: {body[:200]}"}}


def crypt_password(password: str, alg: int, salt: str) -> str:
    if alg == 1:
        return md5_crypt.using(salt=salt).hash(password)
    if alg == 5:
        return sha256_crypt.using(salt=salt, rounds=5000).hash(password)
    if alg == 6:
        return sha512_crypt.using(salt=salt, rounds=5000).hash(password)
    raise ValueError(f"unsupported alg={alg}")


def login_hash(username: str, cipher: str, nonce: str, hash_method: str = "md5") -> str:
    msg = f"{username}:{cipher}:{nonce}".encode()
    method = (hash_method or "md5").lower()
    if method == "sha256":
        return hashlib.sha256(msg).hexdigest()
    if method == "sha512":
        return hashlib.sha512(msg).hexdigest()
    return hashlib.md5(msg).hexdigest()


def login():
    ch = rpc({"jsonrpc": "2.0", "method": "challenge", "params": {"username": USER}, "id": 1})
    if "result" not in ch:
        raise RuntimeError(f"challenge failed: {ch}")
    result = ch["result"]
    alg = result["alg"]
    salt = result["salt"]
    nonce = result["nonce"]
    hash_method = result.get("hash-method", "md5")
    cipher = crypt_password(PASSWORD, alg, salt)
    digest = login_hash(USER, cipher, nonce, hash_method)
    resp = rpc(
        {
            "jsonrpc": "2.0",
            "method": "login",
            "params": {"username": USER, "hash": digest},
            "id": 2,
        }
    )
    if "result" not in resp or "sid" not in resp["result"]:
        err = resp.get("error", {})
        msg = err.get("message", str(resp)) if isinstance(err, dict) else str(resp)
        if "over limit" in msg.lower() or err.get("data", {}).get("wait"):
            wait = err.get("data", {}).get("wait", 600)
            raise RuntimeError(f"login rate-limited — wait {wait}s (~{(int(wait) + 59) // 60} min)")
        raise RuntimeError(f"login failed: {resp}")
    return resp["result"]["sid"]


def call(sid, module, method, args=None):
    return rpc(
        {
            "jsonrpc": "2.0",
            "method": "call",
            "params": [sid, module, method, args or {}],
            "id": 3,
        }
    )


if __name__ == "__main__":
    if not PASSWORD:
        print("GLINET_PASSWORD not set", file=sys.stderr)
        sys.exit(1)
    sid = login()
    if len(sys.argv) > 1 and sys.argv[1] == "_get_sid":
        print(sid)
    elif len(sys.argv) >= 3:
        result = call(
            sid,
            sys.argv[1],
            sys.argv[2],
            json.loads(sys.argv[3]) if len(sys.argv) > 3 else {},
        )
        print(json.dumps(result, indent=2))
    else:
        print(sid)
