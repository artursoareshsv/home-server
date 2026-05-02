#!/usr/bin/env bash
set -euo pipefail

APP_USER="${SUDO_USER:-$USER}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

load_env() {
  set -a
  # shellcheck disable=SC1091
  source "${PROJECT_DIR}/.env"
  set +a
}

require_env() {
  : "${SERVER_IP:?SERVER_IP must be set in .env}"
  : "${PIHOLE_WEBPASSWORD:?PIHOLE_WEBPASSWORD must be set in .env}"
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

  printf 'Timed out waiting for %s\n' "${url}" >&2
  return 1
}

configure_pihole_dns_records() {
  local auth sid csrf host code

  wait_for_url "http://${SERVER_IP}:8081/api/info/version" 90

  auth="$(curl -fsS -X POST "http://${SERVER_IP}:8081/api/auth" \
    -H 'Content-Type: application/json' \
    --data "{\"password\":\"${PIHOLE_WEBPASSWORD}\"}")"

  sid="$(printf '%s' "${auth}" | sed -n 's/.*"sid":"\([^"]*\)".*/\1/p')"
  csrf="$(printf '%s' "${auth}" | sed -n 's/.*"csrf":"\([^"]*\)".*/\1/p')"

  if [ -z "${sid}" ] || [ -z "${csrf}" ]; then
    printf 'Could not authenticate with Pi-hole API.\n' >&2
    return 1
  fi

  for host in \
    jellyfin.home \
    sonarr.home \
    radarr.home \
    prowlarr.home \
    bazarr.home \
    qbittorrent.home \
    pihole.home; do
    code="$(curl -sS -o /tmp/pihole-dns-add.out -w '%{http_code}' \
      -X PUT \
      -H "X-FTL-SID: ${sid}" \
      -H "X-FTL-CSRF: ${csrf}" \
      "http://${SERVER_IP}:8081/api/config/dns/hosts/${SERVER_IP}%20${host}?sid=${sid}")"

    case "${code}" in
      200|201|400)
        printf 'Pi-hole DNS: %-18s -> %s\n' "${host}" "${SERVER_IP}"
        ;;
      *)
        printf 'Failed to configure DNS record for %s. HTTP %s\n' "${host}" "${code}" >&2
        cat /tmp/pihole-dns-add.out >&2 || true
        return 1
        ;;
    esac
  done

  curl -fsS -X DELETE \
    -H "X-FTL-SID: ${sid}" \
    -H "X-FTL-CSRF: ${csrf}" \
    "http://${SERVER_IP}:8081/api/auth?sid=${sid}" >/dev/null 2>&1 || true
}

configure_local_client_dns() {
  local active_connection

  if ! command -v nmcli >/dev/null 2>&1; then
    printf 'nmcli not found; skipping local client DNS setup.\n'
    return 0
  fi

  active_connection="$(nmcli -t -f NAME,DEVICE,TYPE con show --active |
    awk -F: '$3 == "802-11-wireless" || $3 == "802-3-ethernet" { print $1; exit }')"

  if [ -z "${active_connection}" ]; then
    printf 'No active Wi-Fi/Ethernet NetworkManager connection found; skipping local client DNS setup.\n'
    return 0
  fi

  nmcli con mod "${active_connection}" ipv4.ignore-auto-dns yes ipv4.dns "${SERVER_IP}"
  nmcli con mod "${active_connection}" ipv6.ignore-auto-dns yes ipv6.dns ""

  printf 'Local client DNS: %s now uses %s\n' "${active_connection}" "${SERVER_IP}"

  nmcli device reapply "$(nmcli -t -f NAME,DEVICE con show --active |
    awk -F: -v name="${active_connection}" '$1 == name { print $2; exit }')" >/dev/null 2>&1 || true
}

load_env
require_env

if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
  sudo apt update
  sudo apt install -y ca-certificates curl gnupg lsb-release uidmap dnsutils

  for pkg in docker.io docker-compose docker-compose-v2 docker-doc podman-docker containerd runc; do
    sudo apt remove -y "$pkg" 2>/dev/null || true
  done

  sudo install -m 0755 -d /etc/apt/keyrings
  sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
  sudo chmod a+r /etc/apt/keyrings/docker.asc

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
fi

sudo systemctl enable --now docker
sudo usermod -aG docker "${APP_USER}"

sudo mkdir -p \
  /data/media/movies \
  /data/media/series \
  /data/downloads/tv \
  /data/downloads/movies \
  /data/config/jellyfin \
  /data/config/sonarr \
  /data/config/radarr \
  /data/config/prowlarr \
  /data/config/bazarr \
  /data/config/qbittorrent \
  /data/config/caddy/data \
  /data/config/caddy/config \
  /data/config/pihole/etc-pihole

sudo chown -R 1000:1000 /data
sudo chmod -R 775 /data

cd "${PROJECT_DIR}"
sudo docker compose config >/dev/null
sudo docker compose pull
sudo docker compose up -d

configure_pihole_dns_records
configure_local_client_dns

sudo docker compose ps

printf '\nSetup complete. Log out and back in so Docker group membership applies to %s.\n' "${APP_USER}"
printf 'LAN services are available at:\n'
printf '  http://jellyfin.home\n'
printf '  http://sonarr.home\n'
printf '  http://radarr.home\n'
printf '  http://prowlarr.home\n'
printf '  http://bazarr.home\n'
printf '  http://qbittorrent.home\n'
printf '  http://pihole.home\n'
