#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_ROOT="${DATA_ROOT:-/media/artur/STORAGE1/data}"
BACKUP_ENV_FILE="${BACKUP_ENV_FILE:-/etc/home-media/backup.env}"

if [[ -f "${BACKUP_ENV_FILE}" ]]; then
  set -a
  # shellcheck source=/dev/null
  source "${BACKUP_ENV_FILE}"
  set +a
fi

: "${RESTIC_REPOSITORY:?RESTIC_REPOSITORY must be set in ${BACKUP_ENV_FILE}}"
: "${RESTIC_PASSWORD_FILE:?RESTIC_PASSWORD_FILE must be set in ${BACKUP_ENV_FILE}}"

BACKUP_STOP_STACK="${BACKUP_STOP_STACK:-true}"
RESTIC_KEEP_DAILY="${RESTIC_KEEP_DAILY:-7}"
RESTIC_KEEP_WEEKLY="${RESTIC_KEEP_WEEKLY:-4}"
RESTIC_KEEP_MONTHLY="${RESTIC_KEEP_MONTHLY:-12}"

if ! command -v restic >/dev/null 2>&1; then
  echo "restic is not installed. Install it with: sudo apt install restic" >&2
  exit 1
fi

if [[ ! -r "${RESTIC_PASSWORD_FILE}" ]]; then
  echo "Restic password file is missing or unreadable: ${RESTIC_PASSWORD_FILE}" >&2
  exit 1
fi

STORAGE_MOUNT="${STORAGE_MOUNT:-${DATA_ROOT%/data}}"

if ! mountpoint -q "${STORAGE_MOUNT}" || [[ ! -d "${DATA_ROOT}" ]]; then
  echo "Storage mount or data directory is not available: ${STORAGE_MOUNT} -> ${DATA_ROOT}" >&2
  exit 1
fi

paths=(
  "${DATA_ROOT}/config"
  "${PROJECT_DIR}/compose"
  "${PROJECT_DIR}/Makefile"
  "${PROJECT_DIR}/legacy/docker-compose.legacy.yml"
  "${PROJECT_DIR}/Caddyfile"
  "${PROJECT_DIR}/nginx-seerr.conf"
  "${PROJECT_DIR}/scripts/compose-new.sh"
  "${PROJECT_DIR}/setup-and-start.sh"
)

if [[ -f "${PROJECT_DIR}/.env" ]]; then
  paths+=("${PROJECT_DIR}/.env")
fi

stack_stopped=false
restore_stack() {
  if [[ "${stack_stopped}" == true ]]; then
    echo "Starting the new Compose stacks..."
    (cd "${PROJECT_DIR}" && make up)
  fi
}
trap restore_stack EXIT

if [[ "${BACKUP_STOP_STACK,,}" == true ]]; then
  echo "Stopping the new Compose stacks for a consistent application snapshot..."
  (cd "${PROJECT_DIR}" && make down)
  stack_stopped=true
fi

echo "Creating encrypted Restic snapshot..."
restic backup \
  --repo "${RESTIC_REPOSITORY}" \
  --password-file "${RESTIC_PASSWORD_FILE}" \
  --tag home-media \
  --exclude-caches \
  --exclude '**/cache/**' \
  --exclude '**/logs/**' \
  --exclude '**/__pycache__/**' \
  --exclude '**/*.pyc' \
  "${paths[@]}"

echo "Applying retention policy and pruning old data..."
restic forget \
  --repo "${RESTIC_REPOSITORY}" \
  --password-file "${RESTIC_PASSWORD_FILE}" \
  --tag home-media \
  --keep-daily "${RESTIC_KEEP_DAILY}" \
  --keep-weekly "${RESTIC_KEEP_WEEKLY}" \
  --keep-monthly "${RESTIC_KEEP_MONTHLY}" \
  --prune

echo "Checking repository metadata and a sample of repository data..."
restic check \
  --repo "${RESTIC_REPOSITORY}" \
  --password-file "${RESTIC_PASSWORD_FILE}" \
  --read-data-subset 5%

echo "Encrypted backup completed successfully."

BACKUP_SUCCESS_FILE="${BACKUP_SUCCESS_FILE:-/var/lib/home-media-monitor/backup.success}"
install -D -m 0644 /dev/null "${BACKUP_SUCCESS_FILE}"
touch "${BACKUP_SUCCESS_FILE}"

