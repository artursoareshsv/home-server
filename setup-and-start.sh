#!/usr/bin/env bash
set -euo pipefail

APP_USER="${SUDO_USER:-$USER}"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

load_env() {
set -a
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

echo "Timed out waiting for ${url}" >&2
return 1
}

# ----------------------------------------

# Docker install (se necessário)

# ----------------------------------------

if ! command -v docker >/dev/null 2>&1 || ! docker compose version >/dev/null 2>&1; then
sudo apt update
sudo apt install -y ca-certificates curl gnupg lsb-release

sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc

ubuntu_codename="$(. /etc/os-release && echo "${UBUNTU_CODENAME:-$VERSION_CODENAME}")"
arch="$(dpkg --print-architecture)"

printf '%s\n' 
"Types: deb" 
"URIs: https://download.docker.com/linux/ubuntu" 
"Suites: ${ubuntu_codename}" 
"Components: stable" 
"Architectures: ${arch}" 
"Signed-By: /etc/apt/keyrings/docker.asc" |
sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null

sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
fi

sudo systemctl enable --now docker
sudo usermod -aG docker "${APP_USER}"

# ----------------------------------------

# Estrutura de pastas

# ----------------------------------------

# 🔹 HD (media + downloads)

sudo mkdir -p 
/media/artur/STORAGE1/data/media/movies 
/media/artur/STORAGE1/data/media/series 
/media/artur/STORAGE1/data/downloads/movies 
/media/artur/STORAGE1/data/downloads/tv

# 🔹 SSD (configs)

mkdir -p 
"${PROJECT_DIR}/config/jellyfin" 
"${PROJECT_DIR}/config/sonarr" 
"${PROJECT_DIR}/config/radarr" 
"${PROJECT_DIR}/config/prowlarr" 
"${PROJECT_DIR}/config/bazarr" 
"${PROJECT_DIR}/config/seerr" 
"${PROJECT_DIR}/config/qbittorrent" 
"${PROJECT_DIR}/config/caddy/data" 
"${PROJECT_DIR}/config/caddy/config" 
"${PROJECT_DIR}/config/pihole/etc-pihole"

# Permissões configs

sudo chown -R 1000:1000 "${PROJECT_DIR}/config"
sudo chmod -R 775 "${PROJECT_DIR}/config"

# ----------------------------------------

# Subir stack

# ----------------------------------------

cd "${PROJECT_DIR}"

docker compose pull
docker compose up -d

# ----------------------------------------

# Configurar Pi-hole DNS

# ----------------------------------------

configure_pihole_dns_records() {
echo "Configurando Pi-hole DNS..."

wait_for_url "http://${SERVER_IP}:8081/api/info/version" 90

auth="$(curl -fsS -X POST "http://${SERVER_IP}:8081/api/auth" 
-H 'Content-Type: application/json' 
--data "{"password":"${PIHOLE_WEBPASSWORD}"}")"

sid="$(printf '%s' "${auth}" | sed -n 's/.*"sid":"([^"]*)".*/\1/p')"
csrf="$(printf '%s' "${auth}" | sed -n 's/.*"csrf":"([^"]*)".*/\1/p')"

for host in 
jellyfin.home 
sonarr.home 
radarr.home 
prowlarr.home 
bazarr.home 
seerr.home 
qbittorrent.home 
pihole.home; do

```
curl -sS -X PUT \
  -H "X-FTL-SID: ${sid}" \
  -H "X-FTL-CSRF: ${csrf}" \
  "http://${SERVER_IP}:8081/api/config/dns/hosts/${SERVER_IP}%20${host}?sid=${sid}" >/dev/null

echo "DNS: ${host} -> ${SERVER_IP}"
```

done
}

# ----------------------------------------

# Fallback via /etc/hosts

# ----------------------------------------

configure_etc_hosts() {
echo "Atualizando /etc/hosts..."

TMP_FILE=$(mktemp)

grep -v '.home$' /etc/hosts > "$TMP_FILE"

for host in 
jellyfin.home 
sonarr.home 
radarr.home 
prowlarr.home 
bazarr.home 
seerr.home 
qbittorrent.home 
pihole.home; do
echo "${SERVER_IP} ${host}" >> "$TMP_FILE"
done

sudo cp "$TMP_FILE" /etc/hosts
rm "$TMP_FILE"

echo "/etc/hosts atualizado com sucesso"
}

# ----------------------------------------

# Execução final

# ----------------------------------------

load_env
require_env

configure_pihole_dns_records
configure_etc_hosts

echo ""
echo "✅ Setup finalizado!"
echo ""
echo "Acesse:"
echo "http://jellyfin.home"
echo "http://sonarr.home"
echo "http://radarr.home"
echo "http://prowlarr.home"
echo "http://bazarr.home"
echo "http://seerr.home"
echo "http://qbittorrent.home"
echo "http://pihole.home"
