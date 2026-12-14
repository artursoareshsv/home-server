#!/usr/bin/env bash
set -Eeuo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_ROOT="${DATA_ROOT:-/media/artur/STORAGE1/data}"
STORAGE_MOUNT="${STORAGE_MOUNT:-${DATA_ROOT%/data}}"
MONITOR_ENV_FILE="${MONITOR_ENV_FILE:-/etc/home-media/monitor.env}"
STATE_DIR="${MONITOR_STATE_DIR:-/var/lib/home-media-monitor}"

if [[ -f "${MONITOR_ENV_FILE}" ]]; then
  set -a
  # shellcheck source=/dev/null
  source "${MONITOR_ENV_FILE}"
  set +a
fi

if [[ -f "${PROJECT_DIR}/.env" ]]; then
  set -a
  # shellcheck source=/dev/null
  source "${PROJECT_DIR}/.env"
  set +a
fi

STORAGE_WARN_PERCENT="${STORAGE_WARN_PERCENT:-80}"
STORAGE_CRITICAL_PERCENT="${STORAGE_CRITICAL_PERCENT:-90}"
INODE_WARN_PERCENT="${INODE_WARN_PERCENT:-80}"
INODE_CRITICAL_PERCENT="${INODE_CRITICAL_PERCENT:-90}"
MAX_BACKUP_AGE_HOURS="${MAX_BACKUP_AGE_HOURS:-30}"
MAX_TEMPERATURE_C="${MAX_TEMPERATURE_C:-75}"
SMART_DEVICE="${SMART_DEVICE:-}"
UPS_NAME="${UPS_NAME:-}"
UPS_HOST="${UPS_HOST:-localhost}"

mkdir -p "${STATE_DIR}"
issues=()

add_issue() {
  issues+=("$1")
}

storage_total_bytes=null
storage_used_bytes=null
storage_avail_bytes=null
storage_used_percent=null
storage_inode_percent=null

if ! mountpoint -q "${STORAGE_MOUNT}" || [[ ! -d "${DATA_ROOT}" ]]; then
  add_issue "storage mount is unavailable: ${STORAGE_MOUNT}"
else
  storage_used="$(df -P "${DATA_ROOT}" | awk 'NR==2 {gsub(/%/,"",$5); print $5}')"
  storage_inodes="$(df -P -i "${DATA_ROOT}" | awk 'NR==2 {gsub(/%/,"",$5); print $5}')"
  storage_total_bytes="$(df -B1 -P "${DATA_ROOT}" | awk 'NR==2 {print $2}')"
  storage_used_bytes="$(df -B1 -P "${DATA_ROOT}" | awk 'NR==2 {print $3}')"
  storage_avail_bytes="$(df -B1 -P "${DATA_ROOT}" | awk 'NR==2 {print $4}')"
  storage_used_percent="${storage_used}"
  storage_inode_percent="${storage_inodes}"
  if (( storage_used >= STORAGE_CRITICAL_PERCENT )); then
    add_issue "storage usage is ${storage_used}% (critical threshold ${STORAGE_CRITICAL_PERCENT}%)"
  elif (( storage_used >= STORAGE_WARN_PERCENT )); then
    add_issue "storage usage is ${storage_used}% (warning threshold ${STORAGE_WARN_PERCENT}%)"
  fi
  if (( storage_inodes >= INODE_CRITICAL_PERCENT )); then
    add_issue "inode usage is ${storage_inodes}% (critical threshold ${INODE_CRITICAL_PERCENT}%)"
  elif (( storage_inodes >= INODE_WARN_PERCENT )); then
    add_issue "inode usage is ${storage_inodes}% (warning threshold ${INODE_WARN_PERCENT}%)"
  fi
fi

# Publish storage data for the homepage. Caddy serves this file from
# ${PROJECT_DIR}/homepage/storage.json, so the page can render capacity
# without another service or a database.
storage_json_tmp="$(mktemp)"
printf '{"checked_at":"%s","path":"%s","total_bytes":%s,"used_bytes":%s,"avail_bytes":%s,"used_percent":%s,"inode_used_percent":%s}\n' \
  "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
  "${STORAGE_MOUNT}" \
  "${storage_total_bytes}" \
  "${storage_used_bytes}" \
  "${storage_avail_bytes}" \
  "${storage_used_percent}" \
  "${storage_inode_percent}" >"${storage_json_tmp}"
install -m 644 "${storage_json_tmp}" "${PROJECT_DIR}/homepage/storage.json"
rm -f "${storage_json_tmp}"

# --storage-only refreshes the homepage snapshot and stops. It lets the user
# crontab keep storage.json current without the root-owned state and alert
# checks below, so the homepage stays accurate even when the systemd timer is
# not installed.
if [[ "${1:-}" == "--storage-only" ]]; then
  exit 0
fi

if [[ -n "${SMART_DEVICE}" ]]; then
  if ! command -v smartctl >/dev/null 2>&1; then
    add_issue "smartctl is not installed; cannot check ${SMART_DEVICE}"
  elif ! smartctl -H "${SMART_DEVICE}" >/dev/null 2>&1; then
    add_issue "SMART health check failed for ${SMART_DEVICE}"
  else
    smart_temp="$(smartctl -A "${SMART_DEVICE}" 2>/dev/null | awk '/Temperature_Celsius|Airflow_Temperature_Cel|Temperature_Internal/ {for (i=1; i<=NF; i++) if ($i ~ /^[0-9]+$/) value=$i} END {print value}' || true)"
    if [[ -n "${smart_temp}" ]] && (( smart_temp >= MAX_TEMPERATURE_C )); then
      add_issue "disk temperature is ${smart_temp}°C (threshold ${MAX_TEMPERATURE_C}°C): ${SMART_DEVICE}"
    fi
  fi
fi

if command -v sensors >/dev/null 2>&1; then
  max_temp="$(sensors 2>/dev/null | sed -nE 's/.*\+([0-9]+(\.[0-9]+)?)°C.*/\1/p' | sort -nr | head -1 || true)"
  if [[ -n "${max_temp}" ]] && awk "BEGIN { exit !(${max_temp} >= ${MAX_TEMPERATURE_C}) }"; then
    add_issue "host temperature is ${max_temp}°C (threshold ${MAX_TEMPERATURE_C}°C)"
  fi
fi

if [[ -n "${UPS_NAME}" ]]; then
  if ! command -v upsc >/dev/null 2>&1; then
    add_issue "upsc is not installed; cannot check UPS ${UPS_NAME}"
  else
    ups_data="$(upsc "${UPS_NAME}@${UPS_HOST}" 2>/dev/null || true)"
    if [[ -z "${ups_data}" ]]; then
      add_issue "UPS ${UPS_NAME}@${UPS_HOST} is unreachable"
    else
      ups_status="$(awk -F: '/^ups.status:/ {gsub(/^[ \t]+/,"",$2); print $2}' <<<"${ups_data}")"
      ups_charge="$(awk -F: '/^battery.charge:/ {gsub(/^[ \t]+/,"",$2); print $2}' <<<"${ups_data}")"
      [[ "${ups_status}" == *OB* ]] && add_issue "UPS is on battery (${ups_status})"
      if [[ -n "${ups_charge}" ]] && awk "BEGIN { exit !(${ups_charge} < 25) }"; then
        add_issue "UPS battery charge is ${ups_charge}%"
      fi
    fi
  fi
fi

if command -v docker >/dev/null 2>&1 && [[ -f "${PROJECT_DIR}/Makefile" ]]; then
  compose_files=(
    "${PROJECT_DIR}/compose/dns/compose.yaml"
    "${PROJECT_DIR}/compose/media/compose.yaml"
    "${PROJECT_DIR}/compose/edge/compose.yaml"
  )
  while IFS= read -r container; do
    [[ -z "${container}" ]] && continue
    inspect="$(docker inspect --format '{{.Name}} {{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{end}}' "${container}" 2>/dev/null || true)"
    if [[ "${inspect}" == *" unhealthy"* || "${inspect}" == *" exited"* || "${inspect}" == *" dead"* ]]; then
      add_issue "container is not healthy: ${inspect#/}"
    fi
  done < <(
    for compose_file in "${compose_files[@]}"; do
      docker compose --env-file "${PROJECT_DIR}/.env" -f "${compose_file}" ps -aq 2>/dev/null || true
    done | sort -u
  )
fi

# The Home Assistant stack is a separate Compose project.
if command -v docker >/dev/null 2>&1; then
  for container in homeassistant mosquitto; do
    inspect="$(docker inspect --format '{{.Name}} {{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{end}}' "${container}" 2>/dev/null || true)"
    [[ -z "${inspect}" ]] && continue
    if [[ "${inspect}" == *" unhealthy"* || "${inspect}" == *" exited"* || "${inspect}" == *" dead"* ]]; then
      add_issue "container is not healthy: ${inspect#/}"
    fi
  done
fi

backup_stamp="${BACKUP_SUCCESS_FILE:-${STATE_DIR}/backup.success}"
if [[ ! -f "${backup_stamp}" ]]; then
  add_issue "no successful backup has been recorded"
elif (( $(date +%s) - $(stat -c %Y "${backup_stamp}") > MAX_BACKUP_AGE_HOURS * 3600 )); then
  add_issue "last successful backup is older than ${MAX_BACKUP_AGE_HOURS} hours"
fi

if [[ -n "${CLOUDFLARE_TUNNEL_TOKEN:-}" ]] && command -v docker >/dev/null 2>&1; then
  tunnel_container="$(docker compose --env-file "${PROJECT_DIR}/.env" -f "${PROJECT_DIR}/compose/edge/compose.yaml" ps -q cloudflared 2>/dev/null || true)"
  tunnel_state="$(docker inspect --format '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{end}}' "${tunnel_container}" 2>/dev/null || true)"
  [[ -z "${tunnel_state}" || "${tunnel_state}" == *" unhealthy"* || "${tunnel_state}" == exited* ]] && add_issue "Cloudflare Tunnel is not healthy (${tunnel_state:-not running})"
fi

if ((${#issues[@]})); then
  message="$(printf '%s\n' "${issues[@]}")"
  fingerprint="$(printf '%s' "${message}" | sha256sum | cut -d' ' -f1)"
  if [[ "${fingerprint}" != "$(cat "${STATE_DIR}/last-alert" 2>/dev/null || true)" ]]; then
    if [[ -n "${NTFY_URL:-}" ]] && command -v curl >/dev/null 2>&1; then
      ntfy_args=(-H "Title: Home media monitor alert" -H "Priority: high" -H "Tags: warning")
      [[ -n "${NTFY_TOKEN:-}" ]] && ntfy_args+=(-H "Authorization: Bearer ${NTFY_TOKEN}")
      curl --fail --silent --show-error --max-time 15 -X POST "${NTFY_URL}" "${ntfy_args[@]}" --data-binary "${message}" || true
    fi
    printf '%s\n' "${fingerprint}" >"${STATE_DIR}/last-alert"
  fi
  printf 'Home media monitor: ALERT\n%s\n' "${message}" >&2
  exit 1
fi

if [[ -f "${STATE_DIR}/last-alert" ]]; then
  if [[ -n "${NTFY_URL:-}" ]] && command -v curl >/dev/null 2>&1; then
    ntfy_args=(-H "Title: Home media monitor recovered" -H "Priority: default" -H "Tags: white_check_mark")
    [[ -n "${NTFY_TOKEN:-}" ]] && ntfy_args+=(-H "Authorization: Bearer ${NTFY_TOKEN}")
    curl --fail --silent --show-error --max-time 15 -X POST "${NTFY_URL}" "${ntfy_args[@]}" --data-binary "All monitored checks are healthy." || true
  fi
  rm -f "${STATE_DIR}/last-alert"
fi
printf '%s\n' "Home media monitor: OK"
