#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"

if [ ! -f .env ]; then
  echo "Missing .env — run: cp .env.example .env"
  echo "Then edit .env with your LEDVANCE app email and password."
  exit 1
fi

# The .env holds your password; keep it readable only by you.
chmod 600 .env 2>/dev/null || true

if ! docker image inspect ledvance-key-extractor >/dev/null 2>&1; then
  echo "Building image (first run only)..."
  docker build -q -t ledvance-key-extractor .
fi

exec docker run --rm -it --env-file .env ledvance-key-extractor
