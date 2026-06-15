# Local Home Media Stack

Local-only Docker Compose stack with Jellyfin, Sonarr, Radarr, Prowlarr, Bazarr, Seerr, qBittorrent, Pi-hole, and Caddy.

## Start or Rebuild

```bash
cd /home/artur/workspace/jellyfin
cp .env.example .env
# Edit .env before first run.
./setup-and-start.sh
```

The script:

- installs Docker and Docker Compose if needed
- creates the `/data` directory structure
- starts all containers
- configures Pi-hole local DNS records
- configures the local NetworkManager connection to use Pi-hole DNS
- serves apps without ports through Caddy

## URLs

```text
http://jellyfin.home
http://sonarr.home
http://radarr.home
http://prowlarr.home
http://bazarr.home
http://seerr.home
http://overseerr.home
http://qbittorrent.home
http://pihole.home
```

Direct ports still work:

```text
http://192.168.2.20:8096
http://192.168.2.20:8989
http://192.168.2.20:7878
http://192.168.2.20:9696
http://192.168.2.20:6767
http://192.168.2.20:5055
http://192.168.2.20:8080
http://192.168.2.20:8081/admin
```

## Useful Commands

```bash
sudo docker compose ps
sudo docker compose logs --tail=100
sudo docker compose restart caddy
sudo docker logs qbittorrent | grep -i password
```

## Reset Containers Only

Preserves `/media/artur/STORAGE1/data/config`, media, and downloads.

```bash
sudo docker compose down
./setup-and-start.sh
```

## Full Reset

Deletes app config, Pi-hole DNS records, downloads, and media.

```bash
sudo docker compose down
sudo rm -rf /media/artur/STORAGE1/data/config /media/artur/STORAGE1/data/downloads /media/artur/STORAGE1/data/media
./setup-and-start.sh
```
