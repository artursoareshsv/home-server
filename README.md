# Local Home Media Stack

Local Docker Compose stack with Jellyfin, Sonarr, Radarr, Prowlarr, Bazarr, Seerr, qBittorrent, Pi-hole, Caddy, an IP-based homepage, and optional Cloudflare Tunnel remote access.

## Start or Rebuild

```bash
cd /home/artur/workspace/jellyfin
cp .env.example .env
chmod 600 .env
# Edit .env before first run and replace every secret placeholder.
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
- starts Statping-ng at `/uptime` for service, DNS, and external-access monitors

`.env` contains credentials and must remain local. Keep it owned by the account
that runs the stack and use mode `600` (`chmod 600 .env`). Do not commit it or
paste its contents into support requests. The setup script refuses to start
when `.env` is readable by group/other users or when the Pi-hole password is
still the example placeholder.

Compose also requires `PIHOLE_WEBPASSWORD` to be set; there is no fallback
password. Cloudflare Tunnel is optional, but its token must be set in `.env`
before enabling the `cloudflare` profile. Treat both values as secrets and
rotate them through their respective dashboards if exposed.

## URLs

Homepage:

```text
http://192.168.2.20
```

The homepage uses the host you opened it with and links to each service through its path. For example, Jellyfin is available at `/jellyfin/` and Sonarr at `/sonarr/`.

Direct ports:

```text
DNS: 192.168.2.20:53 (Pi-hole)
Torrent peer traffic: 192.168.2.20:6881 TCP/UDP (qBittorrent, optional)
```

The web applications are intentionally not published on separate host ports. Use the Caddy homepage, the local `.home` hostnames, or the authenticated Cloudflare hostname. The Cloudflare Tunnel connects to Caddy at `http://caddy:80`.

## Downloads, hardlinks, and atomic imports

qBittorrent, Sonarr, and Radarr share the same container path: `/data`. The
host layout is:

```text
/media/artur/STORAGE1/data/downloads  -> /data/downloads
/media/artur/STORAGE1/data/media       -> /data/media
```

Sonarr and Radarr should use `/data/media/series` and `/data/media/movies` as
their root folders, and qBittorrent should use `/data/downloads` with its
category directories at `/data/downloads/movies` and `/data/downloads/tv`, and
incomplete data at `/data/downloads/incomplete`. Do not configure a
separate `/downloads` bind mount or use `/downloads` in a download client;
separate container mounts can make imports cross a mount boundary and prevent
hardlinks or atomic renames.

For a completed import, verify the source and library file are on the same
filesystem and inspect their inode/link count:

```bash
stat -c 'device=%d inode=%i links=%h path=%n' \
  /media/artur/STORAGE1/data/downloads/FILE \
  /media/artur/STORAGE1/data/media/movies/MOVIE/FILE
```

Hardlink imports have the same inode and `links` of at least `2`; an atomic
same-filesystem move changes the pathname without copying the file. Sonarr or
Radarr history should also show an import with `Imported`/`Moved` or
`Hardlinked` behavior. Existing library files are not retroactively changed.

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

## Jellyfin hardware transcoding

This host uses the Intel Whiskey Lake UHD 620 integrated GPU through VA-API.
Jellyfin is given `/dev/dri/renderD128`, uses the Intel `iHD` driver, and keeps
short-lived transcode segments in an 8 GiB RAM-backed
`/config/cache/transcodes` filesystem.
Change `JELLYFIN_TRANSCODE_TMPFS_SIZE` in `.env` only when the host has enough
memory; a full transcode workspace can otherwise exhaust RAM. The mount
overlays only Jellyfin's temporary `cache/transcodes` directory; configuration,
metadata, and media remain on persistent storage.

The configured hardware path enables H.264, HEVC, MPEG-2, VC-1, VP8, and VP9
decoding, H.264/HEVC hardware encoding, and hardware HDR tone mapping. AV1
encoding remains disabled because this GPU does not provide it. Subtitle
burn-in can still require CPU work even when video decode/encode is accelerated.

After changing the Compose configuration, recreate Jellyfin:

```bash
docker compose up -d --force-recreate jellyfin
```

Run a repeatable VA-API smoke test against a local video file:

```bash
./verify-jellyfin-transcoding.sh \
  "/media/artur/STORAGE1/data/media/movies/Movie/Movie.mkv"
```

For a real playback check, force a client to transcode to H.264, then inspect
Jellyfin's dashboard playback details and the generated FFmpeg log. The log
must contain `h264_vaapi` or `hevc_vaapi` and `/dev/dri/renderD128`; a direct
playback or audio-only remux is not proof of hardware video transcoding.

## Cloudflare Tunnel

Cloudflare Tunnel is optional and only starts when a tunnel token is present.

1. Create a tunnel and copy its token from the Cloudflare Zero Trust dashboard.
2. Add the token to `.env`:

```bash
CLOUDFLARE_TUNNEL_TOKEN=eyJ...
```

Keep the token on a single line, set `.env` back to mode `600`, and never add
the real token to `.env.example` or version control.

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

## Monitoring and notifications

Statping-ng is included in the Compose stack and appears on the homepage at
`http://SERVER_IP/uptime` on the LAN and
`https://home.areslab.com.br/uptime` through the existing Cloudflare Tunnel.

```bash
curl -I http://SERVER_IP/uptime
```

Create Statping-ng monitors for the Caddy routes, Pi-hole DNS, and the
Cloudflare hostname. Configure its notification provider and send a test
notification. Docker health, storage, SMART, temperature, UPS, and backup
freshness remain covered by `monitor-host.sh`.

The host monitor checks the storage mount, free space, inode usage, configured
SMART device, temperatures, optional NUT UPS, container health, Cloudflare
Tunnel, and backup age every 15 minutes. Install its configuration and timer:

```bash
sudo install -o root -g root -m 600 monitor.env.example /etc/home-media/monitor.env
sudoedit /etc/home-media/monitor.env
sudo install -m 755 monitor-host.sh /home/artur/workspace/jellyfin/monitor-host.sh
sudo install -m 644 systemd/home-media-monitor.service systemd/home-media-monitor.timer /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now home-media-monitor.timer
systemctl status home-media-monitor.timer
```

Set `NTFY_URL` to a private ntfy topic (and `NTFY_TOKEN` when required).
Alerts are deduplicated until the condition changes, and a recovery notice is
sent when checks return to normal. The monitor needs `smartmontools` and
`lm-sensors` for disk/temperature checks; install them with
`sudo apt install smartmontools lm-sensors`. For a UPS, install and configure
NUT on the host, verify `upsc UPS_NAME@localhost`, then set `UPS_NAME`.

For storage replacement, stop Compose, replace the disk, recreate the mount at
`/media/artur/STORAGE1`, restore `/data/config` from Restic, and run
`./setup-and-start.sh`. Verify SMART health and a Restic restore before deleting
the failed disk.

Check service readiness with:

```bash
sudo docker compose ps
```

All service images are pinned by digest in `docker-compose.yml`. To upgrade an
image, choose and test a new version, update both its digest and adjacent
version comment, then run `docker compose config --quiet` before deploying.

## Encrypted Backups

The repository includes a Restic backup workflow for application configuration and stack definitions. It does not back up media or downloads. Configure the Restic repository on a different disk, NAS, or off-site S3-compatible service; a repository on `STORAGE1` does not protect against failure of that disk.

Install and configure it:

```bash
sudo apt install restic
sudo install -d -o artur -g artur -m 700 /etc/home-media
sudo install -o artur -g artur -m 600 backup.env.example /etc/home-media/backup.env
sudoedit /etc/home-media/backup.env
sudo install -o artur -g artur -m 600 /dev/null /etc/home-media/restic-password
sudoedit /etc/home-media/restic-password
```

Initialize the repository once, using the repository and password configured above:

```bash
set -a
source /etc/home-media/backup.env
set +a
sudo -u artur restic init --repo "$RESTIC_REPOSITORY" --password-file "$RESTIC_PASSWORD_FILE"
```

Run and verify the first backup manually:

```bash
sudo /home/artur/workspace/jellyfin/backup.sh
sudo /home/artur/workspace/jellyfin/restore-test.sh
```

Enable the daily systemd timer:

```bash
sudo install -m 644 systemd/home-media-backup.service /etc/systemd/system/home-media-backup.service
sudo install -m 644 systemd/home-media-backup.timer /etc/systemd/system/home-media-backup.timer
sudo systemctl daemon-reload
sudo systemctl enable --now home-media-backup.timer
systemctl list-timers home-media-backup.timer
```

The backup script stops the Compose stack by default to create a consistent snapshot of SQLite-backed application data, then starts it again. Set `BACKUP_STOP_STACK=false` if that outage is unacceptable. The backup contains application configuration, databases, Compose/Caddy configuration, setup scripts, and `.env` when present; it excludes media and downloads.

Because the backup service runs as root to read all container-owned configuration files, inspect the repository with `sudo restic ...` as well.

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
