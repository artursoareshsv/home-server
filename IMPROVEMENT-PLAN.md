# Home Media Server Improvement Plan

This document tracks possible improvements for the Jellyfin home-media server.

Status values:

- `TODO` — identified but not started
- `IN PROGRESS` — actively being worked on
- `COMPLETED` — implemented and verified
- `CANCELED` — intentionally not implementing
- `BLOCKED` — requires a decision, hardware, or external dependency

Last reviewed: 2026-11-06

## Current baseline

- Docker Compose stack with Caddy, Jellyfin, Sonarr, Radarr, Prowlarr, Bazarr, Seerr, qBittorrent, Pi-hole, and optional Cloudflare Tunnel.
- Media, downloads, and application configuration are stored under `/media/artur/STORAGE1/data`.
- Jellyfin has access to `/dev/dri/renderD128` for hardware transcoding.
- Sonarr and Radarr use the shared `/data` path, which is a good foundation for hardlinks and atomic moves.
- Compose configuration currently validates successfully.
- Most services use floating `latest` image tags.
- Most service ports are currently published on all host interfaces; the intended public access path is Cloudflare Tunnel to Caddy at `http://caddy:80`.
- An encrypted Restic backup workflow is defined, but its repository still needs to be configured, initialized, and restored successfully.
- `README.md` references `.env.example`, but `.env.example` is currently missing.

## Priority 1 — security and recoverability

### Keep public service access while removing redundant host-port exposure

- Status: `COMPLETED`
- Priority: Critical
- Files: `docker-compose.yml`
- Decision: Keep all required services available remotely through their Cloudflare hostnames and Caddy routes. Do not remove public service access.
- Findings: Jellyfin, Sonarr, Radarr, Prowlarr, Bazarr, Seerr, qBittorrent, and Pi-hole administration ports are also published directly on the host, including IPv6 where Docker supports it. Those direct ports bypass Cloudflare Access and Caddy.
- Plan:
  - Keep Caddy published on host port `80`; this remains the origin reached by the Cloudflare Tunnel service URL `http://caddy:80`.
  - Remove redundant direct web `ports` entries from Jellyfin, Sonarr, Radarr, Prowlarr, Bazarr, Seerr, qBittorrent Web UI, and Pi-hole.
  - Keep qBittorrent peer port `6881` published only if incoming peer connections are desired; this is separate from the Web UI.
  - Keep Pi-hole DNS port `53` published because LAN clients need it for DNS.
  - Update README direct-port documentation after the change.
  - Validate every Caddy path and Cloudflare hostname before and after removing direct ports.
- Authentication requirement: Cloudflare Access is sufficient for the Cloudflare path only when every public hostname/path is covered by an Access application and a default-deny policy. It does not protect direct host ports, LAN IP access, or any router port-forward that bypasses Cloudflare.
- Verification:
  - Confirm the Cloudflare Tunnel route remains `http://caddy:80`.
  - Confirm each Caddy route works through the Cloudflare hostname, including WebSockets and application logins.
  - Confirm direct service ports are no longer listening externally.
  - Confirm Pi-hole DNS and qBittorrent peer connectivity still work as intended.
- Completion notes (2026-11-06): Removed the redundant web port publications. Caddy remains published on port 80, Pi-hole DNS remains on port 53, and qBittorrent peer traffic remains on TCP/UDP 6881. Compose validation passed, all containers are running, Caddy configuration validation passed, internal Caddy routes returned expected responses, and the public homepage plus `/jellyfin/`, `/sonarr/`, and `/seerr/` paths responded through `https://home.areslab.com.br`.

### Document and verify remote access explicitly

- Status: `TODO`
- Priority: Critical
- Files: `Caddyfile`, `docker-compose.yml`, Cloudflare Tunnel configuration
- Plan:
  - Continue using Cloudflare Tunnel and Caddy as the remote access path.
  - Use Cloudflare Access for the administrative services, with explicit allow policies and default deny behavior.
  - Keep qBittorrent, Prowlarr, Sonarr, Radarr, and Pi-hole administration available remotely only through their authenticated Cloudflare/Caddy routes.
  - Consider Tailscale/WireGuard as an additional private-admin option, not as a replacement for the intended public service paths.
  - Document the Cloudflare hostname and its ingress rules in this repository without storing credentials.
- Verification: test every service from outside the LAN, test an unauthenticated request, and test a direct LAN/IP request to confirm the intended access policy.

### Add encrypted, tested backups

- Status: `COMPLETED`
- Priority: Critical
- Files: `backup.sh`, `restore-test.sh`, `backup.env.example`, `systemd/home-media-backup.service`, `systemd/home-media-backup.timer`, `README.md`
- Back up:
  - `/media/artur/STORAGE1/data/config`
  - `docker-compose.yml`
  - `Caddyfile`
  - `nginx-seerr.conf`
  - `setup-and-start.sh`
  - `.env` through a secure backup mechanism
- Plan:
  - Use Restic, Kopia, or Borg.
  - Store encrypted backups on a separate disk and preferably off-site.
  - Define retention and alert on failed backups.
  - Perform a restoration test before calling this complete.
- Verification: restore the stack configuration and at least one application configuration into a temporary location.
- Implementation notes (2026-11-06): Added encrypted Restic backup and restore-test scripts, retention/pruning, repository checks, and a daily systemd timer. The backup runs as root because several container configuration files are root-owned; disposable cache/log paths are excluded. A snapshot was created successfully, 6,344 files were restored and verified, and the daily timer is enabled. The repository is on the separate system SSD; an off-site copy remains a recommended follow-up.

### Remove unsafe defaults and improve secret handling

- Status: `COMPLETED`
- Priority: High
- Files: `docker-compose.yml`, `.env.example`, `README.md`
- Findings: Pi-hole has a fallback password of `change-this-password`; `.env.example` is missing.
- Plan:
  - Require secrets instead of providing usable defaults.
  - Add a safe `.env.example` containing placeholders only.
  - Document permissions for `.env`.
  - Consider Docker secrets or another secret manager for tunnel and administrator credentials.
- Verification: startup fails clearly when required secrets are absent, and no real secret is committed.
- Completion notes (2026-11-06): Added `.env.example` with placeholders only, removed the Pi-hole fallback password, and made Compose fail when `PIHOLE_WEBPASSWORD` is unset. The setup script requires `.env` mode `600` and rejects the example password. README documents local secret storage, permissions, and Cloudflare token handling; no real credentials were added.

## Priority 2 — reliability and operations

### Pin container versions or digests

- Status: `COMPLETED`
- Priority: High
- Files: `docker-compose.yml`
- Findings: Almost all application images use `latest`, making upgrades and rollbacks unpredictable.
- Plan:
  - Pin versions or immutable image digests.
  - Upgrade deliberately and record upgrades.
  - Use Renovate or Diun for update notifications rather than blind automatic upgrades.
  - Keep a documented rollback procedure.
- Verification: no production service uses an unreviewed floating tag.
- Completion notes (2026-11-06): Replaced every floating image tag with a reviewed immutable digest. The selected image versions are recorded in comments beside each image, and updates now require an explicit digest review.

### Add health checks and readiness dependencies

- Status: `COMPLETED`
- Priority: High
- Files: `docker-compose.yml`
- Findings: Seerr and Pi-hole have health reporting; most services do not.
- Plan:
  - Add health checks for Caddy, Jellyfin, Sonarr, Radarr, Prowlarr, Bazarr, qBittorrent, cloudflared, and Seerr's proxy.
  - Use `depends_on` health conditions where startup ordering matters.
  - Monitor real application endpoints rather than only open TCP ports.
- Verification: `docker compose ps` reports meaningful health state and failed services generate an alert.
- Completion notes (2026-11-06): Added application endpoint health checks for Caddy, Jellyfin, Sonarr, Radarr, Prowlarr, Bazarr, qBittorrent, the Seerr reverse-proxy, and cloudflared tunnel readiness; retained the existing Seerr and Pi-hole checks. Seerr-nginx waits for Seerr, Caddy waits for Seerr-nginx, and cloudflared waits for Caddy. Compose validation passed and the health-check commands were exercised against the running services.

### Add monitoring and notifications

- Status: `COMPLETED`
- Priority: High
- Plan:
  - Use a path-aware status dashboard for service, DNS, and external-access checks.
  - Add notifications through email, ntfy, Discord, or another preferred channel.
  - Monitor backup success, storage capacity, container health, and Cloudflare Tunnel connectivity.
  - Add resource dashboards later only if needed; Prometheus/Grafana is optional rather than required.
- Verification: stop a test container and confirm an alert is received.
- Completion notes (2026-11-06): Added Statping-ng at `/uptime` through the
  existing Caddy/Cloudflare path and retained a host-side monitor with
  deduplicated ntfy alerts. The host monitor checks backup age, container
  health, storage, SMART, temperatures, UPS state, and Cloudflare Tunnel state.

### Protect against a missing storage mount

- Status: `TODO`
- Priority: High
- Files: `setup-and-start.sh`, system mount configuration
- Finding: If `STORAGE1` is not mounted, Docker could create empty directories on the root filesystem and start services against the wrong location.
- Plan:
  - Check that `/media/artur/STORAGE1` is a mounted filesystem before creating directories or starting Compose.
  - Fail with a clear message if the mount is absent.
  - Configure a persistent `/etc/fstab` entry or systemd mount if appropriate.
- Verification: test the script with the storage mount unavailable without starting containers.

### Add storage, SMART, temperature, and UPS monitoring

- Status: `COMPLETED`
- Priority: Medium
- Plan:
  - Monitor free space, inode usage, disk health, and temperatures.
  - Configure SMART checks for the storage device.
  - Add a UPS and NUT integration if the media server or disks are important.
  - Alert before storage reaches a critical threshold.
- Verification: confirm a test alert and document disk replacement/recovery steps.
- Completion notes (2026-11-06): Added 15-minute checks for the storage mount,
  capacity, inode usage, optional SMART health, lm-sensors temperatures, and
  optional NUT UPS status. Thresholds, ntfy delivery, recovery behavior, and
  disk replacement/Restic recovery steps are documented in `README.md`.

### Add Docker log rotation and resource limits

- Status: `TODO`
- Priority: Medium
- Files: `docker-compose.yml`, Docker daemon configuration
- Plan:
  - Configure bounded container logs.
  - Add sensible CPU and memory limits/reservations where a runaway service could affect Jellyfin.
  - Avoid limits so restrictive that transcoding or media scans fail.
- Verification: inspect container configuration and confirm logs cannot grow without bound.

## Priority 3 — media workflow and performance

### Verify hardlinks and atomic moves

- Status: `COMPLETED`
- Priority: High
- Files: `docker-compose.yml`, Sonarr/Radarr/qBittorrent settings
- Findings: The media/downloads storage is on one filesystem, but the original configuration used a split `/downloads` bind mount for qBittorrent and Sonarr/Radarr. That layout could make imports cross a container mount boundary, so the actual hardlink behavior needed verification.
- Plan:
  - Use one consistent container path, preferably `/data`, across qBittorrent, Sonarr, and Radarr.
  - Keep downloads and media below the same top-level filesystem.
  - Test that imported files have the expected hardlink count and that imports are instant moves where appropriate.
- Verification: check inode/link counts and Sonarr/Radarr import history for hardlinks or atomic moves.
- Completion notes (2026-11-06): Standardized qBittorrent, Sonarr, and Radarr on the single `/data` container path. qBittorrent now uses `/data/downloads` and Sonarr/Radarr use `/data/media/...`; the prior split `/downloads` bind mount was removed. The host storage was verified as one ext4 filesystem, existing qBittorrent torrent locations were migrated, and controlled checks confirmed hardlinks retain the same inode with link count 2 while same-filesystem renames complete atomically. Existing library files currently have link count 1, so no previously imported item was retroactively hardlinked; future imports must be checked in the application history and with `stat`.

### Review Jellyfin hardware transcoding

- Status: `COMPLETED`
- Priority: High
- Files: `docker-compose.yml`, Jellyfin settings
- Findings: `/dev/dri/renderD128` is passed through and the render group is configured, but actual Jellyfin transcoding has not been verified in this review.
- Plan:
  - Confirm the correct QSV or VA-API mode for the host GPU.
  - Enable only codecs supported by the hardware.
  - Test H.264, HEVC, subtitles, and HDR-to-SDR tone mapping.
  - Watch GPU utilization during a real transcode.
  - Consider placing the transcode cache on SSD or tmpfs if appropriate.
- Verification: capture a successful hardware-transcoded playback and confirm GPU activity.
- Completion notes (2026-11-06): Confirmed the host GPU is Intel Whiskey Lake-U
  UHD 620 and selected VA-API on `/dev/dri/renderD128`; Jellyfin reports the
  Intel `iHD` driver and exposes the VA-API/QSV codec paths. Added an 8 GiB
  RAM-backed `/config/cache/transcodes` workspace and a repeatable
  `verify-jellyfin-transcoding.sh` smoke test. A 10-second H.264 source test
  completed at 10.9x realtime with `h264_vaapi`; a 10-second HEVC HDR source
  test decoded and encoded successfully at 6.8x realtime. Jellyfin's existing
  tone-mapping and subtitle extraction settings remain enabled. The previous
  playback sample was audio-only because the client direct-streamed the HEVC
  video, so it was not counted as hardware video-transcoding evidence.

### Improve media quality automation

- Status: `TODO`
- Priority: Medium
- Plan:
  - Review Sonarr/Radarr quality profiles, custom formats, naming, and upgrade rules using TRaSH Guides.
  - Review Bazarr language profiles, subtitle providers, scoring, and subtitle sync behavior.
  - Ensure completed downloads are removed only after seeding rules are satisfied.
- Verification: test a new movie, episode, subtitle, upgrade, and torrent cleanup workflow.

### Consider a download VPN boundary

- Status: `TODO`
- Priority: Medium
- Plan:
  - Evaluate routing qBittorrent through a WireGuard/OpenVPN client container such as Gluetun.
  - Ensure the VPN has a kill switch and that qBittorrent cannot fall back to the normal network.
  - Decide whether indexer traffic also requires separate treatment.
- Verification: confirm the torrent client has no network connectivity when the VPN is down and verify the observed public IP.

## Priority 4 — maintainability and configuration quality

### Improve setup script safety and idempotency

- Status: `TODO`
- Priority: High
- Files: `setup-and-start.sh`
- Plan:
  - Validate the storage mount before directory creation.
  - Run `docker compose config --quiet` before starting services.
  - Replace fragile JSON parsing with `jq` or a safer API client.
  - Make failures in Pi-hole setup visible instead of silently continuing.
  - Add a dry-run mode.
  - Document the required logout/re-login after adding the user to the Docker group.
  - Add confirmation and backup checks before destructive reset operations.
- Verification: run the script twice and confirm it is safe and repeatable; test expected failure cases.

### Make `/etc/hosts` management non-destructive

- Status: `TODO`
- Priority: High
- Files: `setup-and-start.sh`
- Finding: `configure_etc_hosts()` rewrites the file and removes lines matching `.home$`, potentially affecting unrelated entries.
- Plan:
  - Manage a clearly delimited block between markers such as `# BEGIN home-media` and `# END home-media`.
  - Preserve all unrelated host entries.
  - Use fixed-string matching where possible.
- Verification: run the script against a test hosts file containing unrelated `.home` entries.

### Add and maintain `.env.example`

- Status: `TODO`
- Priority: High
- Files: `.env.example`, `README.md`
- Include placeholders for:
  - `SERVER_IP`
  - `TZ`
  - `PIHOLE_WEBPASSWORD`
  - `CLOUDFLARE_TUNNEL_TOKEN`
  - `RENDER_GID`
- Verification: a new user can copy `.env.example` and understand every required setting without receiving any real secret.

### Tighten filesystem permissions

- Status: `TODO`
- Priority: Medium
- Files: `setup-and-start.sh`
- Findings: The script recursively applies `775` and UID/GID `1000:1000` to all application configuration.
- Plan:
  - Use the permissions required by each image rather than broad permissions everywhere.
  - Keep secrets and databases inaccessible to unrelated users where practical.
  - Consider per-service groups if multiple host users need access.
- Verification: services continue to work while unrelated host users cannot read sensitive configuration.

### Reduce unnecessary container capabilities

- Status: `TODO`
- Priority: Medium
- Files: `docker-compose.yml`
- Finding: Pi-hole has `NET_ADMIN`, `SYS_TIME`, and `SYS_NICE`; some may not be required for this deployment.
- Plan:
  - Confirm which capabilities are required by the enabled Pi-hole features.
  - Remove unnecessary capabilities.
  - Document any capability that remains.
- Verification: Pi-hole DNS, web UI, and any intentionally enabled DHCP features still work.

### Improve Compose structure

- Status: `TODO`
- Priority: Low
- Files: `docker-compose.yml`
- Plan:
  - Consider a base Compose file plus optional production/remote-access overlays.
  - Add labels describing service ownership and backup requirements.
  - Keep internal-only services off published host ports.
  - Add explicit network names only if they simplify external tooling or firewall rules.
- Verification: LAN-only, remote-access, and maintenance workflows can be started independently and predictably.

## Priority 5 — proxy and user experience

### Simplify Seerr reverse proxying

- Status: `TODO`
- Priority: Medium
- Files: `Caddyfile`, `nginx-seerr.conf`
- Finding: The current setup relies on many `sub_filter` and `proxy_redirect` rules, which are fragile when Seerr changes its frontend.
- Plan:
  - Check whether current Seerr base-URL/reverse-proxy settings can eliminate the Nginx rewrite layer.
  - If the layer remains necessary, add a focused regression test for login, images, API calls, and browser refreshes.
- Verification: test `/seerr/`, login, Plex login/loading, images, search, requests, and browser refreshes through both LAN and remote paths.

### Make Caddy routing safer and clearer

- Status: `TODO`
- Priority: Medium
- Files: `Caddyfile`
- Findings:
  - HTTPS is disabled in Caddy because the current design appears to rely on Cloudflare Tunnel for external TLS.
  - The catch-all route rewrites unknown paths to Seerr.
  - Cloudflare trusted proxy behavior is not explicitly documented/configured.
- Plan:
  - Document the TLS boundary clearly.
  - Configure trusted proxies only when the source ranges and deployment path are known.
  - Replace the broad Seerr catch-all with explicit routes and a normal homepage/404 fallback.
- Verification: test direct LAN access, Cloudflare access, client IP logging, and unknown paths.

### Improve the homepage

- Status: `TODO`
- Priority: Low
- Files: `homepage/index.html`
- Plan:
  - Add service health indicators or link to a status dashboard.
  - Display only services available to the current access context.
  - Add a clear remote/LAN indicator.
  - Add accessible labels and optional icons while keeping the page lightweight.
- Verification: test mobile, desktop, LAN hostname, IP address, and Cloudflare hostname behavior.

## Optional future services

These are not required for the current stack but may be useful later:

- Statping-ng — path-aware uptime and alerting dashboard.
- Dozzle — lightweight Docker log viewer.
- Audiobookshelf — audiobooks and podcasts.
- Navidrome — music streaming.
- Immich — photo management, if storage and backups are sufficient.
- Readarr — books, if desired.
- Tailscale or WireGuard — private remote access.
- Prometheus/Grafana — deeper metrics if Statping-ng is no longer enough.

Do not add services until backups, storage monitoring, and access control are in place.

## References

- [Jellyfin hardware acceleration](https://jellyfin.org/docs/general/post-install/transcoding/hardware-acceleration/)
- [Jellyfin container installation](https://jellyfin.org/docs/general/installation/container/)
- [Servarr Docker guide](https://github.com/Servarr/Wiki/blob/master/docker-guide.md)
- [TRaSH Guides hardlinks and atomic moves](https://trash-guides.info/File-and-Folder-Structure/Hardlinks-and-Instant-Moves/)
- [Docker Compose production guidance](https://docs.docker.com/compose/how-tos/production/)
- [Docker Compose trust model](https://docs.docker.com/compose/trust-model/)
- [Caddy reverse proxy documentation](https://caddyserver.com/docs/caddyfile/directives/reverse_proxy)

## Change log

- 2026-11-24 — Refreshed the homepage storage snapshot from the user crontab via `monitor-host.sh --storage-only`, so it works without root.
- 2026-11-24 — Dropped the standalone status dashboard; the homepage now shows service health and media-storage capacity.
- 2026-11-19 — Replaced Statping-ng with the path-aware uptime dashboard in `../uptime-dashboard/`.
- 2026-11-06 — Completed the encrypted backup implementation, first snapshot, restore verification, and systemd timer activation.
- 2026-11-06 — Removed redundant web UI host-port publications while preserving Cloudflare Tunnel access through Caddy.
- 2026-11-06 — Initial audit and improvement plan created.

## Re do
Statping-ng is a horrible UI. Uptime looks better. So we need to find something else.

Resolved 2026-11-24: dropped the standalone status dashboard. The homepage now
shows service health and media-storage capacity directly, with no separate
status service to maintain.
