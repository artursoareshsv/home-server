#!/usr/bin/env bash
set -euo pipefail

APP_USER="${SUDO_USER:-$USER}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA_ROOT="/media/artur/STORAGE1/data"

load_env() {
  if [[ ! -f "${PROJECT_DIR}/.env" ]]; then
    echo "Missing .env. Copy .env.example to .env and edit it first." >&2
    exit 1
  fi

  local env_mode
  env_mode="$(stat -c '%a' "${PROJECT_DIR}/.env")"
  local env_permissions=$((8#${env_mode}))
  if (( (env_permissions & 077) != 0 )); then
    echo "Refusing to use ${PROJECT_DIR}/.env: permissions must be 600 (run: chmod 600 .env)." >&2
    exit 1
  fi

  set -a
  # shellcheck source=/dev/null
  source "${PROJECT_DIR}/.env"
  set +a
}

require_env() {
  : "${SERVER_IP:?SERVER_IP must be set in .env}"
  : "${PIHOLE_WEBPASSWORD:?PIHOLE_WEBPASSWORD must be set in .env}"

  if [[ "${PIHOLE_WEBPASSWORD}" == REPLACE_ME_* || "${PIHOLE_WEBPASSWORD}" == change-this-password ]]; then
    echo "PIHOLE_WEBPASSWORD still contains the placeholder from .env.example; set a unique password first." >&2
    exit 1
  fi
}

wait_for_url() {
  local url="$1"
  local attempts="${2:-60}"

  for _ in $(seq 1 "${attempts}"); do
    if curl -fsS "${url}" >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done

  echo "Timed out waiting for ${url}" >&2
  return 1
}

install_docker_if_needed() {
  if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
    return 0
  fi

  sudo apt update
  sudo apt install -y ca-certificates curl gnupg lsb-release

  sudo install -m 0755 -d /etc/apt/keyrings
  sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  sudo chmod a+r /etc/apt/keyrings/docker.asc

  local ubuntu_codename
  local arch
  ubuntu_codename="$(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")"
  arch="$(dpkg --print-architecture)"

  printf '%s\n' \
    "Types: deb" \
    "URIs: https://download.docker.com/linux/ubuntu" \
    "Suites: ${ubuntu_codename}" \
    "Components: stable" \
    "Architectures: ${arch}" \
    "Signed-By: /etc/apt/keyrings/docker.asc" |
    sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null

  sudo apt update
  sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
}

prepare_directories() {
  sudo mkdir -p \
    "${DATA_ROOT}/media/movies" \
    "${DATA_ROOT}/media/series" \
    "${DATA_ROOT}/downloads/movies" \
    "${DATA_ROOT}/downloads/tv" \
    "${DATA_ROOT}/config/jellyfin" \
    "${DATA_ROOT}/config/sonarr" \
    "${DATA_ROOT}/config/radarr" \
    "${DATA_ROOT}/config/prowlarr" \
    "${DATA_ROOT}/config/bazarr" \
    "${DATA_ROOT}/config/seerr" \
    "${DATA_ROOT}/config/qbittorrent" \
    "${DATA_ROOT}/config/caddy/data" \
    "${DATA_ROOT}/config/caddy/config" \
    "${DATA_ROOT}/config/pihole/etc-pihole" \
    "${DATA_ROOT}/config/statping"

  sudo chown -R 1000:1000 "${DATA_ROOT}/config"
  sudo chmod -R 775 "${DATA_ROOT}/config"
}

start_stack() {
  local compose_cmd=(docker compose)

  if [[ -n "${CLOUDFLARE_TUNNEL_TOKEN:-}" ]]; then
    compose_cmd+=(--profile cloudflare)
    echo "Cloudflare Tunnel token found; starting the Cloudflare profile."
  else
    echo "CLOUDFLARE_TUNNEL_TOKEN is empty; starting without Cloudflare Tunnel."
  fi

  cd "${PROJECT_DIR}"
  "${compose_cmd[@]}" pull
  "${compose_cmd[@]}" up -d
}

configure_pihole_dns_records() {
  echo "Configuring Pi-hole local DNS records..."

  wait_for_url "http://${SERVER_IP}:8081/api/info/version" 90

  local auth
  local sid
  local csrf
  auth="$(curl -fsS -X POST "http://${SERVER_IP}:8081/api/auth" \
    -H 'Content-Type: application/json' \
    --data "{\"password\":\"${PIHOLE_WEBPASSWORD}\"}")"

  sid="$(printf '%s' "${auth}" | sed -n 's/.*"sid":"\([^"]*\)".*/\1/p')"
  csrf="$(printf '%s' "${auth}" | sed -n 's/.*"csrf":"\([^"]*\)".*/\1/p')"

  if [[ -z "${sid}" || -z "${csrf}" ]]; then
    echo "Could not authenticate with Pi-hole; skipping local DNS records." >&2
    return 0
  fi

  local host
  for host in \
    jellyfin.home \
    sonarr.home \
    radarr.home \
    prowlarr.home \
    bazarr.home \
    seerr.home \
    overseerr.home \
    qbittorrent.home \
    pihole.home; do
    curl -sS -X PUT \
      -H "X-FTL-SID: ${sid}" \
      -H "X-FTL-CSRF: ${csrf}" \
      "http://${SERVER_IP}:8081/api/config/dns/hosts/${SERVER_IP}%20${host}?sid=${sid}" >/dev/null

    echo "DNS: ${host} -> ${SERVER_IP}"
  done
}

configure_etc_hosts() {
  echo "Updating /etc/hosts..."

  local tmp_file
  local host
  tmp_file="$(mktemp)"

  if ! grep -v '.home$' /etc/hosts >"${tmp_file}"; then
    rm -f "${tmp_file}"
    return 1
  fi

  for host in \
    jellyfin.home \
    sonarr.home \
    radarr.home \
    prowlarr.home \
    bazarr.home \
    seerr.home \
    overseerr.home \
    qbittorrent.home \
    pihole.home; do
    echo "${SERVER_IP} ${host}" >>"${tmp_file}"
  done

  if ! sudo cp "${tmp_file}" /etc/hosts; then
    rm -f "${tmp_file}"
    return 1
  fi

  rm -f "${tmp_file}"

  echo "/etc/hosts updated."
}

print_urls() {
  echo ""
  echo "Setup finished."
  echo ""
  echo "Dashboard:"
  echo "http://${SERVER_IP}"
  echo ""
  echo "Direct LAN links:"
  echo "http://${SERVER_IP}:8096     Jellyfin"
  echo "http://${SERVER_IP}:5055     Seerr"
  echo "http://${SERVER_IP}:8989     Sonarr"
  echo "http://${SERVER_IP}:7878     Radarr"
  echo "http://${SERVER_IP}:9696     Prowlarr"
  echo "http://${SERVER_IP}:6767     Bazarr"
  echo "http://${SERVER_IP}:8080     qBittorrent"
  echo "http://${SERVER_IP}:8081/admin Pi-hole"
  echo ""

  if [[ -n "${CLOUDFLARE_TUNNEL_TOKEN:-}" ]]; then
    echo "Cloudflare Tunnel is enabled. Open the dashboard through your configured Cloudflare hostname when away from home."
  else
    echo "Cloudflare Tunnel is not enabled. Add CLOUDFLARE_TUNNEL_TOKEN to .env, then rerun this script."
  fi
}

load_env
require_env
install_docker_if_needed

sudo systemctl enable --now docker
sudo usermod -aG docker "${APP_USER}"

prepare_directories
start_stack
configure_pihole_dns_records
configure_etc_hosts
print_urls
