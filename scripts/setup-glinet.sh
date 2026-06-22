#!/usr/bin/env bash
# One-time setup: passlib venv for GL.iNet alg-5 login
set -euo pipefail
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 -m venv "$DIR/.venv"
"$DIR/.venv/bin/pip" install -q -r "$DIR/requirements.txt"
echo "OK: .venv ready. Test: ./scripts/glinet-rpc.sh system get_status"
