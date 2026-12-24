#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

if [ ! -f .env ]; then
  echo "Missing .env — run: cp .env.example .env"
  echo "Then edit .env with your LEDVANCE app email and password."
  exit 1
fi

chmod 600 .env 2>/dev/null || true

if ! docker image inspect ledvance-key-extractor >/dev/null 2>&1; then
  echo "Building image (first run only)..."
  docker build -q -t ledvance-key-extractor .
fi

echo "Fetching device keys from the LEDVANCE API..."
printf '\n' | docker run --rm -i --env-file .env ledvance-key-extractor | tee keys.txt
chmod 600 keys.txt 2>/dev/null || true

echo
echo "Saved to keys.txt (chmod 600). Keep it private."
echo "Match each device id to an IP in devices-scan.txt."
