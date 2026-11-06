# Local Home Media Stack

Local Docker Compose stack with Jellyfin, Sonarr, Radarr, Prowlarr, Bazarr, Seerr, qBittorrent, Pi-hole, Caddy, an IP-based homepage, and optional Cloudflare Tunnel remote access.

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
- serves a homepage at `http://SERVER_IP`
- starts Cloudflare Tunnel when `CLOUDFLARE_TUNNEL_TOKEN` is set
- configures Pi-hole local DNS records for optional `.home` names
- configures `/etc/hosts` on the server for optional `.home` names

## URLs

Homepage:

```text
http://192.168.2.20
```

The homepage uses the host you opened it with and links to each service through its path. For example, Jellyfin is available at `/jellyfin/` and Sonarr at `/sonarr/`.

Direct ports:

```text
http://192.168.2.20:8096
http://192.168.2.20:5055
http://192.168.2.20:8989
http://192.168.2.20:7878
http://192.168.2.20:9696
http://192.168.2.20:6767
http://192.168.2.20:8080
http://192.168.2.20:8081/admin
```

Optional local DNS names, if your device uses Pi-hole:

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

## Cloudflare Tunnel

Cloudflare Tunnel is optional and only starts when a tunnel token is present.

1. Create a tunnel and copy its token from the Cloudflare Zero Trust dashboard.
2. Add the token to `.env`:

```bash
CLOUDFLARE_TUNNEL_TOKEN=eyJ...
```

3. Start or rebuild:

```bash
./setup-and-start.sh
```

After the `cloudflared` container starts, open the hostname configured for the tunnel, for example `https://home.areslab.com.br`. The dashboard links use paths on that hostname.

## Useful Commands

```bash
sudo docker compose ps
sudo docker compose logs --tail=100
sudo docker compose restart caddy
sudo docker compose --profile cloudflare logs --tail=100 cloudflared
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
