#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

echo "Scanning LAN for Tuya/LEDVANCE devices (~18s)..."
docker run --rm --network host -v "$PWD:/data" -w /data python:3.12-slim \
  bash -c "pip install -q tinytuya >/dev/null 2>&1 && python scan_devices.py"

echo
echo "Saved snapshot.json (device id -> current IP)."
