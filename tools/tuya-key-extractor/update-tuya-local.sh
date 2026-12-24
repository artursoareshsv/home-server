#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

VER="${1:-}"
if [ -z "$VER" ]; then
  echo "Usage: ./update-tuya-local.sh VERSION"
  echo "Example: ./update-tuya-local.sh 2026.10.0"
  exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading tuya-local $VER..."
curl -fsSL -o "$TMP/t.tar.gz" \
  "https://github.com/make-all/tuya-local/archive/refs/tags/${VER}.tar.gz"
tar -xzf "$TMP/t.tar.gz" -C "$TMP"

echo "Replacing /config/custom_components/tuya_local ..."
docker exec homeassistant rm -rf /config/custom_components/tuya_local
docker cp "$TMP/tuya-local-${VER}/custom_components/tuya_local" \
  homeassistant:/config/custom_components/

echo "Re-applying the dynamic-IP discovery patch..."
./patch-discovery.sh --no-restart

echo "Restarting Home Assistant..."
docker restart homeassistant
echo "Done: tuya-local $VER installed (dynamic-IP patch applied)."
