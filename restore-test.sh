#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_ENV_FILE="${BACKUP_ENV_FILE:-/etc/home-media/backup.env}"

if [[ -f "${BACKUP_ENV_FILE}" ]]; then
  set -a
  # shellcheck source=/dev/null
  source "${BACKUP_ENV_FILE}"
  set +a
fi

: "${RESTIC_REPOSITORY:?RESTIC_REPOSITORY must be set in ${BACKUP_ENV_FILE}}"
: "${RESTIC_PASSWORD_FILE:?RESTIC_PASSWORD_FILE must be set in ${BACKUP_ENV_FILE}}"

if ! command -v restic >/dev/null 2>&1; then
  echo "restic is not installed. Install it with: sudo apt install restic" >&2
  exit 1
fi

restore_root="$(mktemp -d -t home-media-restore.XXXXXX)"
cleanup() {
  rm -rf "${restore_root}"
}
trap cleanup EXIT

echo "Restoring the latest home-media snapshot to ${restore_root}..."
restic restore latest \
  --repo "${RESTIC_REPOSITORY}" \
  --password-file "${RESTIC_PASSWORD_FILE}" \
  --tag home-media \
  --target "${restore_root}"

expected=(
  "${restore_root}/media/artur/STORAGE/data/config"
  "${restore_root}${PROJECT_DIR}/compose/dns/compose.yaml"
  "${restore_root}${PROJECT_DIR}/compose/media/compose.yaml"
  "${restore_root}${PROJECT_DIR}/compose/edge/compose.yaml"
  "${restore_root}${PROJECT_DIR}/compose/assistant/compose.yaml"
  "${restore_root}${PROJECT_DIR}/compose/runner/compose.yaml"
  "${restore_root}${PROJECT_DIR}/Caddyfile"
  "${restore_root}${PROJECT_DIR}/scripts/setup-home-assistant.sh"
  "${restore_root}${PROJECT_DIR}/setup-and-start.sh"
)

for item in "${expected[@]}"; do
  if [[ ! -e "${item}" ]]; then
    echo "Restore verification failed; missing: ${item}" >&2
    exit 1
  fi
done

echo "Restore verification passed. The restored files were removed from ${restore_root}."

