#!/usr/bin/env bash
set -euo pipefail

APP_USER="${SUDO_USER:-$USER}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
STACK_DIR="${PROJECT_DIR}/compose/assistant"
ENV_FILE="${STACK_DIR}/.env"
ENV_EXAMPLE="${STACK_DIR}/.env.example"
DATA_ROOT="${DATA_ROOT:-/media/artur/STORAGE/data}"
CONFIG_DIR="${DATA_ROOT}/config/homeassistant"
MOSQUITTO_DIR="${DATA_ROOT}/config/mosquitto"
MOSQUITTO_IMAGE="eclipse-mosquitto:2@sha256:75d6662dee52c947dc9dd9c29f1d8d7ffef78ddaf38001caa09755681e8bbc98"
MATTER_DIR="${DATA_ROOT}/config/matter-server"
# The Matter.js Server image runs as UID/GID 1000 by default.
MATTER_UID="${MATTER_UID:-1000}"
MATTER_GID="${MATTER_GID:-1000}"

ensure_env() {
  if [[ -f "${ENV_FILE}" ]]; then
    return 0
  fi

  if [[ ! -f "${ENV_EXAMPLE}" ]]; then
    echo "Missing ${ENV_FILE} and ${ENV_EXAMPLE}." >&2
    exit 1
  fi

  local password
  password="$(head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  umask 077
  sed "s|^MQTT_PASSWORD=.*|MQTT_PASSWORD=${password}|" \
    "${ENV_EXAMPLE}" >"${ENV_FILE}"
  chmod 600 "${ENV_FILE}"

  # When the script is run with sudo, keep .env editable by the real user.
  if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
    chown "${SUDO_USER}:" "${ENV_FILE}" 2>/dev/null || true
  fi

  echo "Created ${ENV_FILE} with a generated MQTT password."
}

load_env() {
  if [[ ! -f "${ENV_FILE}" ]]; then
    echo "Missing ${ENV_FILE}. Copy ${ENV_EXAMPLE} to ${ENV_FILE} and edit it first." >&2
    exit 1
  fi

  local env_mode
  env_mode="$(stat -c '%a' "${ENV_FILE}")"
  local env_permissions=$((8#${env_mode}))
  if (( (env_permissions & 077) != 0 )); then
    echo "Refusing to use ${ENV_FILE}: permissions must be 600 (run: chmod 600 ${ENV_FILE})." >&2
    exit 1
  fi

  set -a
  # shellcheck source=/dev/null
  source "${ENV_FILE}"
  set +a
}

require_env() {
  : "${SERVER_IP:?SERVER_IP must be set in .env}"
  : "${MQTT_USER:?MQTT_USER must be set in .env}"
  : "${MQTT_PASSWORD:?MQTT_PASSWORD must be set in .env}"

  if [[ "${MQTT_PASSWORD}" == REPLACE_ME_* || ${#MQTT_PASSWORD} -lt 16 ]]; then
    echo "MQTT_PASSWORD must be a unique password of at least 16 characters." >&2
    exit 1
  fi
}

require_docker() {
  if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
    echo "Docker with the Compose plugin is required." >&2
    echo "Install it with the media stack's setup-and-start.sh first." >&2
    exit 1
  fi

  if docker info >/dev/null 2>&1; then
    DOCKER=(docker)
  else
    DOCKER=(sudo docker)
  fi
}

prepare_directories() {
  sudo mkdir -p \
    "${CONFIG_DIR}" \
    "${MOSQUITTO_DIR}/data" \
    "${MOSQUITTO_DIR}/log" \
    "${MATTER_DIR}"

  # The Mosquitto image runs as the mosquitto user (UID/GID 1883).
  sudo chown -R 1883:1883 "${MOSQUITTO_DIR}/data" "${MOSQUITTO_DIR}/log"
  sudo chmod -R 750 "${MOSQUITTO_DIR}/data" "${MOSQUITTO_DIR}/log"

  # The Matter.js Server runs unprivileged as UID/GID 1000.
  sudo chown -R "${MATTER_UID}:${MATTER_GID}" "${MATTER_DIR}"
  sudo chmod -R 750 "${MATTER_DIR}"

  local file
  for file in configuration.yaml automations.yaml scripts.yaml scenes.yaml; do
    if [[ ! -e "${CONFIG_DIR}/${file}" ]]; then
      sudo install -o root -g root -m 644 \
        "${STACK_DIR}/config/${file}" "${CONFIG_DIR}/${file}"
    fi
  done
}

generate_mosquitto_password() {
  local passwd_file="${MOSQUITTO_DIR}/passwd"

  if [[ -s "${passwd_file}" ]]; then
    echo "Mosquitto password file already exists; leaving it unchanged."
    return 0
  fi

  echo "Creating Mosquitto password file for user ${MQTT_USER}..."
  "${DOCKER[@]}" run --rm \
    --entrypoint /usr/bin/mosquitto_passwd \
    -v "${MOSQUITTO_DIR}:/mosquitto/data" \
    "${MOSQUITTO_IMAGE}" \
    -b -c /mosquitto/data/passwd "${MQTT_USER}" "${MQTT_PASSWORD}"

  sudo chown 1883:1883 "${passwd_file}"
  sudo chmod 640 "${passwd_file}"
}

start_stack() {
  cd "${STACK_DIR}"
  "${DOCKER[@]}" compose pull
  "${DOCKER[@]}" compose up -d
}

print_urls() {
  echo ""
  echo "Setup finished."
  echo ""
  echo "Home Assistant:"
  echo "  LAN (direct):  http://${SERVER_IP}:8123"
  echo "  LAN (Caddy):   http://homeassistant.home/"
  echo "  Remote:        https://ha.areslab.com.br/"
  echo ""
  echo "MQTT broker:"
  echo "  ${SERVER_IP}:1883 (user: ${MQTT_USER})"
  echo ""
  echo "Matter server:"
  echo "  WebSocket: ws://127.0.0.1:5580/ws"
  echo "  Dashboard: http://127.0.0.1:5580/"
  echo ""
  echo "Next steps:"
  echo "  1. Open the LAN URL and complete Home Assistant onboarding."
  echo "  2. In Home Assistant, add the MQTT integration:"
  echo "     broker 127.0.0.1, port 1883, user ${MQTT_USER},"
  echo "     password from ${ENV_FILE}."
  echo "  3. In Home Assistant, add the Matter integration:"
  echo "     Settings -> Devices & services -> Add integration -> Matter,"
  echo "     deselect the add-on option, then use ws://127.0.0.1:5580/ws."
  echo "  4. Add the public hostname ha.areslab.com.br -> http://caddy:80"
  echo "     in the Cloudflare Tunnel dashboard."
  echo "  5. Protect the public hostname with a Cloudflare Access policy."
  echo ""
  echo "If http://homeassistant.home/ does not resolve yet, rerun"
  echo "./setup-and-start.sh or add the Pi-hole DNS record manually."
}

ensure_env
load_env
require_env
require_docker

if [[ "${EUID}" -eq 0 ]]; then
  APP_USER="${SUDO_USER:-root}"
fi

sudo systemctl enable --now docker >/dev/null 2>&1 || true
if [[ "${EUID}" -ne 0 ]] && ! id -nG "${APP_USER}" | grep -qw docker; then
  sudo usermod -aG docker "${APP_USER}"
  echo "Added ${APP_USER} to the docker group; log out and back in if docker still needs sudo."
fi

prepare_directories
generate_mosquitto_password
start_stack
print_urls
