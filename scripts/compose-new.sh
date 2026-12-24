#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "${ROOT_DIR}"
compose() { docker compose --env-file "${ROOT_DIR}/.env" -f "$1" "${@:2}"; }
assistant_compose() { docker compose --env-file "${ROOT_DIR}/compose/assistant/.env" -f compose/assistant/compose.yaml "$@"; }
runner_compose() { docker compose --env-file "${ROOT_DIR}/compose/runner/.env" -f compose/runner/compose.yaml "$@"; }
case "${1:-config}" in
  config)
    compose compose/media/compose.yaml config --quiet
    compose compose/edge/compose.yaml config --quiet
    compose compose/dns/compose.yaml config --quiet
    assistant_compose config --quiet
    runner_compose config --quiet
    echo "Compose configuration is valid. Nothing was started."
    ;;
  network) docker network inspect proxy >/dev/null 2>&1 || docker network create proxy ;;
  up-media) compose compose/media/compose.yaml up -d ;;
  up-assistant) assistant_compose up -d ;;
  up-runner) runner_compose up -d ;;
  up-edge)
    if grep -q '^CLOUDFLARE_TUNNEL_TOKEN=.' .env; then
      docker compose --env-file "${ROOT_DIR}/.env" --profile cloudflare -f compose/edge/compose.yaml up -d
    else
      compose compose/edge/compose.yaml up -d
    fi
    ;;
  up-dns) compose compose/dns/compose.yaml up -d ;;
  *) echo "Usage: $0 {config|network|up-media|up-assistant|up-runner|up-edge|up-dns}" >&2; exit 2 ;;
esac
