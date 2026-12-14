# Jellyfin 12 upgrade + plugin rollout plan

**Status:** Upgrade executed 2026-11-25 21:10 (12.4.0). Plugin/theme phase **complete** 2026-11-25 21:35; Intro Skipper analysis running.
**Prepared:** 2026-11-25
**Owner:** artur
**Scope:** upgrade the `jellyfin` service from 10.11.11 to 12.4, then install Intro Skipper, a Media Bar, and the Nebula theme.

---

## 1. Why upgrade at all

The plugin requests and the server version are coupled:

- **Nebula** is built for Jellyfin 12. Upstream explicitly says it "only partly works" on 10.x.
- **Intro Skipper** has a current 12.x build (`12.0.x`); the 10.11 line stops at `1.10.11.24`.
- **Media Bar**: the officially 12-compatible plugin is IAmParadox27's `3.0.2.0`. Media Bar Enhanced (`3.12.0.0`) is built against the 10.11 plugin ABI and is only reported to work on 12.x by the community.

Doing the upgrade first means each plugin is installed once, on the version it targets, instead of installing 10.11 builds that Jellyfin 12 refuses to load.

> **Hard rule from the Jellyfin 12 release notes:** 10.11 plugins do **not** load on 12.0. Remove third-party plugins *before* upgrading. There are none installed here, which makes this unusually clean.

---

## 2. Verified current state (not assumed)

Checked on 2026-11-25 against the running containers and files on disk:

| Item | Value |
|---|---|
| Jellyfin version | `10.11.11` (`/System/Info/Public`) |
| Image | `lscr.io/linuxserver/jellyfin@sha256:c123ef2f82195e377d8ca3df275f13f9dfa5c6e61b195958662b42b5e54362ab` (`10.11.11ubu2404-ls36`, Ubuntu 24.04 base) |
| Config dir | `/media/artur/STORAGE1/data/config/jellyfin` → `/config` |
| Database | `/config/data/data/jellyfin.db`, 11 MB, SQLite + WAL |
| Library size | 2,815 items; metadata 625 MB; cache 74 MB |
| Free space | 257 GB on `/media/artur/STORAGE1` |
| Base URL | `/jellyfin` (`network.xml`), HTTP 8096 internal, published only through Caddy |
| Hardware transcoding | VAAPI, `/dev/dri/renderD128`, HW encoding on, tonemapping on (`bt2390`, VPP on) |
| Transcode tmpfs | 8 GB at `/config/cache/transcodes` — confirmed in use |
| Users | 1 (`artur`); no names that differ only by capitalisation |
| Third-party plugins | **none** (only built-in provider config XMLs: OMDb, TMDb, StudioImages, MusicBrainz) |
| API keys | `Arr`, `Seerr` (used by Sonarr/Radarr and Seerr) |
| Clients seen | 18 devices |
| Restart policy | `unless-stopped`; no Watchtower/autoheal |
| Backups | `backup.sh` (restic, encrypted, stops whole stack), `restore-test.sh`; daily timer at 03:30 ±30 min |

**Already-passing pre-flight checks:** target version reachable, no duplicate usernames, no plugins to remove, enough disk, single admin user.

---

## 3. Target image

Jellyfin 12.x LinuxServer images are **only published on Ubuntu 26.04** (`ubu2604`); there is no `12.x-ubu2404` fallback. That makes post-upgrade hardware-transcode verification mandatory.

| Field | Value |
|---|---|
| Tag | `12.4ubu2604-ls61` |
| Digest (as of 2026-11-25) | `sha256:1c60c32d1de1529cc58ea6c7879dd47f89d0d88082b085a66214243de3150b5c` |
| Upstream | Jellyfin `12.4` (released 2026-10-26, .NET 10.0.14, no new DB migration vs 12.3) |

Keep the repo's pin-by-digest convention. Re-resolve the digest at execution time, because LinuxServer may publish a newer `-lsNN` build:

```bash
curl -s https://hub.docker.com/v2/repositories/linuxserver/jellyfin/tags/12.4ubu2604-ls61 \
  | python3 -c 'import sys,json; print(json.load(sys.stdin)["digest"])'
```

Compose change (comment + image line only):

```diff
-    # LinuxServer Jellyfin 10.11.11ubu2404-ls36; update deliberately and review the digest.
-    image: lscr.io/linuxserver/jellyfin@sha256:c123ef2f82195e377d8ca3df275f13f9dfa5c6e61b195958662b42b5e54362ab
+    # LinuxServer Jellyfin 12.4ubu2604-ls61; update deliberately and review the digest.
+    image: lscr.io/linuxserver/jellyfin@sha256:1c60c32d1de1529cc58ea6c7879dd47f89d0d88082b085a66214243de3150b5c
```

---

## 4. Compatibility matrix for the requested features

| Feature | 10.11.11 build | 12.4 build | Repository / source | Notes |
|---|---|---|---|---|
| Intro Skipper | `1.10.11.24` | `12.0.8.0` | `https://intro-skipper.org/manifest.json` | Manifest is version-aware. Needs ffmpeg ≥ 7.1.3; 12.4 image ships newer. |
| Intro Skipper: Segment Editor | `1.0.76.0` | `12.0.21.0` | same repo | Optional companion. |
| File Transformation | `3.0.3.0` | `3.0.3.0` | `https://www.iamparadox.dev/jellyfin/plugins/manifest.json` | Required for injection-based web features in Docker. |
| Media Bar (IAmParadox27) | `3.0.2.0` | `3.0.2.0` | same repo | Official 12.0–12.4 support; needs File Transformation 3.x. **Recommended.** |
| Media Bar Enhanced (CodeDevMLH) | `3.12.0.0` | none published | `https://raw.githubusercontent.com/CodeDevMLH/jellyfin-plugin-manifest/refs/heads/main/manifest.json` | `targetAbi 10.11.0.0`. Community reports it runs on 12.2; **not officially supported**. |
| Nebula theme (CSS) | partial / unsupported | supported | `https://cdn.jsdelivr.net/gh/nemesbak/jellyfin-nebula@main/nebula.css` | Pure CSS via Custom CSS. Pin a commit after validating. |
| Nebula carousel (JS) | n/a | supported | `nebula-home.js` from the same repo | Optional. Needs JS injection; see §8.3. |

**Client coverage:** CSS/JS features (Nebula, Media Bar) only apply to clients that embed Jellyfin Web: browsers, Jellyfin Media Player, official Android/iOS apps. Android TV, Swiftfin, Roku and Kodi use native UIs and will not show them. Intro Skipper is server-side (MediaSegments) and works wherever the client supports segments.

---

## 5. Pre-flight checklist

Do all of this while 10.11.11 is still running.

- [ ] Announce a maintenance window; ask users to stop playback.
- [ ] Schedule **outside 03:30–04:30** to avoid the backup timer.
- [ ] Confirm the working tree state before editing (there are existing uncommitted changes):
      ```bash
      cd /home/artur/workspace/home-server
      git status --short
      ```
      Commit or stash unrelated work first, so the upgrade diff is reviewable.
- [ ] Re-confirm the server version:
      ```bash
      curl -s http://127.0.0.1/jellyfin/System/Info/Public | python3 -m json.tool
      ```
- [ ] Re-check usernames (case-insensitive duplicates break the 12.0 migration):
      ```bash
      # via API once authenticated: GET /Users, compare names case-insensitively
      ```
      Verified today: safe.
- [ ] Confirm no third-party plugins:
      ```bash
      find /media/artur/STORAGE1/data/config/jellyfin/data/plugins -maxdepth 1 -mindepth 1
      ```
      Expected: only `configurations/` and `.jellyfin-plugin`.
- [ ] Save copies of `encoding.xml`, `network.xml`, `system.xml`, and the current compose file:
      ```bash
      D=/media/artur/STORAGE1/data/config/jellyfin
      mkdir -p /media/artur/STORAGE1/backups/pre-jf12
      cp -a "$D"/{encoding,network,system}.xml /media/artur/STORAGE1/backups/pre-jf12/
      cp -a docker-compose.yml /media/artur/STORAGE1/backups/pre-jf12/
      ```
- [ ] Pull the new image **before** stopping anything:
      ```bash
      docker compose pull jellyfin
      ```
- [ ] Pause the 15-minute monitor during the window (optional; it will otherwise alert while Jellyfin is down):
      ```bash
      sudo systemctl stop home-media-monitor.timer
      ```
- [ ] Confirm the `jellyfin` healthcheck path still exists in 12.x (`/health`) immediately after upgrade; if not, fix the healthcheck before leaving it unattended.

---

## 6. Backup and rollback point

The 12.0 migration rewrites the database. **Downgrading the image alone is not a rollback** — 10.11 cannot open a 12-migrated DB. The only rollback is: restore the pre-upgrade config + run the old image.

### 6.1 Restic snapshot (primary)

```bash
cd /home/artur/workspace/home-server
sudo ./backup.sh            # stops the stack, snapshots config + compose, restarts it
sudo ./restore-test.sh      # prove the snapshot is restorable
```

Record the snapshot ID and note the target path:

```bash
sudo bash -c 'set -a; . /etc/home-media/backup.env; set +a; restic snapshots --tag home-media | tail -5'
```

> `backup.sh` excludes `cache/` and `logs/` and stops the **whole** Compose stack for consistency. That is fine inside the window.

### 6.2 Cold file-level copy (secondary, independent of restic)

```bash
mkdir -p /media/artur/STORAGE1/backups
docker compose stop
sudo tar --numeric-owner -cpzf \
  "/media/artur/STORAGE1/backups/jellyfin-pre12-$(date +%F-%H%M).tgz" \
  -C /media/artur/STORAGE1/data/config jellyfin
sudo tar -tzf /media/artur/STORAGE1/backups/jellyfin-pre12-*.tgz | head   # verify readable
```

Keep this copy until 12.4 has run cleanly for at least a week.

### 6.3 Rollback procedure (tested on paper, run only if needed)

```bash
cd /home/artur/workspace/home-server
docker compose stop jellyfin

# restore only the Jellyfin config tree from restic
sudo bash -c 'set -a; . /etc/home-media/backup.env; set +a; \
  restic restore latest --target / \
  --include /media/artur/STORAGE1/data/config/jellyfin'

# or from the cold tar:
# sudo tar --numeric-owner -xpzf /media/artur/STORAGE1/backups/jellyfin-pre12-*.tgz \
#   -C /media/artur/STORAGE1/data/config

# revert the image line to the 10.11.11 digest
#   sha256:c123ef2f82195e377d8ca3df275f13f9dfa5c6e61b195958662b42b5e54362ab
docker compose up -d --no-deps jellyfin
```

---

## 7. Execution runbook

1. **Snapshot first** (§6). Do not skip.
2. **Edit the image pin** (§3). Keep the change isolated in its own commit.
3. **Stop only Jellyfin:**
   ```bash
   docker compose stop jellyfin
   ```
4. **Start the new image:**
   ```bash
   docker compose up -d --no-deps jellyfin
   ```
5. **Watch the migration and do not restart it mid-flight:**
   ```bash
   docker compose logs -f jellyfin
   ```
   - Expect database migration lines, then a startup-complete line.
   - On this library (11 MB DB, 2,815 items) the migration should be minutes, not hours.
   - The healthcheck may flap while migrations run. Docker will mark it unhealthy but **will not restart it** (the restart policy does not act on health). Do not "fix" it by restarting.
   - If it fails, the log names the cause. Most common: duplicate usernames (ruled out) or a leftover 10.11 plugin (none). Restore from §6 and fix on 10.11.

6. **Verify the server is up:**
   ```bash
   curl -s http://127.0.0.1/jellyfin/System/Info/Public | python3 -m json.tool
   curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1/jellyfin/health
   ```

7. **Run the required full library scan** (12.0 clears auto-resolved alternate versions until a scan rebuilds them):
   ```bash
   # UI: Dashboard → Libraries → Scan All Libraries
   # or API: POST /Library/Refresh
   ```
   Let it finish before judging missing items. First scan is slower than normal.

8. **Hard refresh the web client** (`Ctrl+Shift+R`) and clear app caches on devices.

9. **Verify playback**, then hardware transcoding:
   ```bash
   ./verify-jellyfin-transcoding.sh ...
   ```
   Confirm VAAPI is still active on the Ubuntu 26.04 base (see risk R1).

10. **Re-enable the monitor timer** and confirm `/health`:
    ```bash
    sudo systemctl start home-media-monitor.timer
    ```

11. **Commit** the compose change (`image` pin + this runbook) only after the server is stable.

---

## 8. Plugin rollout (after the upgrade, not during)

Install in this order; one restart at the end is enough unless a plugin prompts.

### 8.1 Intro Skipper (server-side, works on all clients)

Repository: `https://intro-skipper.org/manifest.json`

1. Dashboard → Plugins → Repositories → add the URL.
2. Catalog → **Intro Skipper** → install the `12.0.x` build.
3. Restart Jellyfin.
4. Dashboard → Scheduled Tasks → run **Detect and Analyze Media Segments** (name varies slightly by version). This is CPU-heavy and can run for hours; it is resumable.
5. Dashboard → Intro Skipper → **Timestamps**: confirm segments exist for a season.
6. Play an episode in a client that supports MediaSegments; the Skip button should appear. Configure auto-skip/behaviour in the plugin settings.
7. Optional: install **Segment Editor** / **File Transformation** for tuning the skip-button timeout. Intro Skipper works without File Transformation.

Notes: no media files are modified; results live in the plugin data. Re-run the analysis only when new episodes are added.

### 8.2 Media Bar (client-side, web-wrapper only)

Two options; the decision is to **test both after the upgrade**, starting with Option A.

**Option A — Media Bar (IAmParadox27), recommended on 12:**
- Repository: `https://www.iamparadox.dev/jellyfin/plugins/manifest.json`
- Install **File Transformation 3.0.3.0** first, then **Media Bar 3.0.2.0**.
- File Transformation is required in Docker; without it nothing is injected.
- Restart, hard refresh, then configure libraries in the Media Bar settings.

**Option B — Media Bar Enhanced (CodeDevMLH), feature-richer but unsupported on 12:**
- Repository: `https://raw.githubusercontent.com/CodeDevMLH/jellyfin-plugin-manifest/refs/heads/main/manifest.json`
- Latest is `3.12.0.0`, `targetAbi 10.11.0.0`. Community reports it running on 12.2; Jellyfin 12 officially only loads plugins built for its ABI.
- If chosen: install File Transformation, install MBE, restart, hard refresh, and test. Keep Option A as the fallback if the bar does not render.
- Known interaction: Nebula has been reported to break MBE's play-button layout; fix with Custom CSS or switch to Option A.

Either way: verify on web/JMP/mobile, and set expectations that Android TV/Swiftfin/Roku will not show it.

### 8.3 Nebula theme

**Theme CSS (safe, no injection):**
1. Dashboard → General/Branding (label differs in 12) → **Custom CSS**.
2. Paste this as the **first line**:
   ```css
   @import url('https://cdn.jsdelivr.net/gh/nemesbak/jellyfin-nebula@main/nebula.css');
   ```
3. Save, then `Ctrl+Shift+R`.
4. Add at most one option line below it, e.g. accent colour:
   ```css
   @import url('https://cdn.jsdelivr.net/gh/nemesbak/jellyfin-nebula@main/opciones/acento-oceano.css');
   ```
   Available accents: coral, esmeralda, oceano, rosa, oro, blanco. Other options: minimal header, hide libraries/favourites/more, text title, centred card text, no animations.
5. After validating, **pin the URL to a commit** instead of `@main` so a theme update cannot silently break the UI. This matches the repo's existing pin-everything policy.

**Optional home carousel (JS):** **out of scope for this rollout** (decision: CSS-only Nebula). If it is revisited later, prefer File Transformation script injection over the upstream installer, which mounts `/var/run/docker.sock`.

The carousel is optional; the CSS theme is the main visual change and carries no injection risk.

---

## 9. Integration checks after upgrade

Jellyfin 12 disables legacy authorization by default and removes `/emby/*` and `/mediabrowser/*`. This can break integrations that worked on 10.11.

- [ ] **Seerr** and **Sonarr/Radarr** can still reach Jellyfin (their API keys are `Seerr` and `Arr`).
      - Test the connection in each app.
      - If they return 401, they are using a deprecated auth form. Update them to send:
        `Authorization: MediaBrowser Token="<key>"`
      - If the key itself is rejected, recreate it in Jellyfin and update the app.
- [ ] **Caddy** still serves `http://jellyfin.home` and `/jellyfin/`; WebSockets work (dashboard activity/remote control).
- [ ] No reverse-proxy rules reference `/emby/` (none do today).
- [ ] **qBittorrent/Bazarr/Prowlarr** are unaffected (separate services), but confirm the homepage health tiles are all green.
- [ ] Old clients: update the app; remove and re-add the server if it still fails. Legacy-only clients are the expected casualties of 12.
- [ ] The `Arr`/`Seerr` API keys still appear in Dashboard → API Keys and are still valid.

---

## 10. Risk register

| ID | Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|---|
| R1 | Ubuntu 26.04 base changes Intel VAAPI/iHD behaviour; tonemapping or 10-bit decode regresses | Medium | High (transcoding) | Run `verify-jellyfin-transcoding.sh`; fall back to software or pin an earlier 12.x `-lsNN`; no ubu2404 12.x exists |
| R2 | Database migration fails or takes longer than expected | Low (small DB, no plugins, no dup users) | High | Tested restic + cold tar; restore drill; don't restart mid-migration |
| R3 | Seerr/Sonarr/Radarr break on legacy auth removal | Medium | Medium | §9 checks; switch to `MediaBrowser Token` header |
| R4 | Media Bar Enhanced does not render on 12 (unsupported ABI) | Medium | Low | Use IAmParadox27 Media Bar 3.0.2.0 |
| R5 | Nebula `@main` changes/breaks the UI | Medium over time | Low | Pin to a commit; CSS-only fallback |
| R6 | Nebula carousel helper gets `docker.sock` | Low (optional) | High | Prefer File Transformation; avoid the helper container |
| R7 | Native TV / Swiftfin users expect the theme/bar | High | Low | Document client matrix |
| R8 | Healthcheck flaps during migration and something restarts the container | Low (no autoheal/Watchtower) | High | Do not add a health-based restarter during the window |
| R9 | Backup window collision at 03:30 | Low | Medium | Schedule outside 03:30–04:30 |

---

## 11. Decisions (2026-11-25)

1. **Execute now**, in this session.
2. **Media Bar:** test **both** after the upgrade, starting with IAmParadox27 `3.0.2.0`, then swap to Media Bar Enhanced `3.12.0.0` and compare. Keep the first working one as the fallback.
3. **Nebula:** CSS theme only. The optional JS carousel is **not** in scope. No `docker.sock` helper container.
4. **Credential handoff:** **Quick Connect** — a one-time code is approved in the Jellyfin UI and exchanged for a revocable session token. No password enters the chat, so the account password does not need to be rotated. Fallbacks if Quick Connect is unavailable: a temporary API key or a `chmod 600` password file read by the helper without printing it (`JF_TOKEN_FILE` / `JF_PW_FILE`).

### Access notes discovered during execution

- Shell user `artur` is uid **1001**; the Jellyfin config is owned by uid **1000** (`esther-reis`) and is **not writable** by `artur`. The container writes plugins/DB as uid 1000, so normal operation is fine.
- A **rollback restore** therefore needs `sudo` (or a one-off container running as uid 1000). The happy path does not.
- `backup.sh` stops the **entire** Compose stack and writes its success marker under `/var/lib/home-media-monitor` (root-owned). For a Jellyfin-only window we snapshot with `restic` directly: stop only `jellyfin`, back up its config plus the Compose/Caddy files, then verify with `restore-test.sh`.

---

## 12. Execution log (2026-11-25)

| Time | Step | Result |
|---|---|---|
| 21:07 | Stopped `jellyfin` only | other services untouched |
| 21:07 | Cold copy via throwaway container (root, read-only mount) | `.../pre-jf12/jellyfin-config-2026-11-25-2107.tgz`, 715 MB, includes DB + both DataProtection keys; `gzip -t` OK |
| 21:07 | Restic | **not re-run**: repo `/var/backups/home-media-restic` has root-owned objects and `artur` cannot read it. Last successful systemd snapshot: 2026-11-25 03:33 (pre-upgrade). `backup.sh` / `restore-test.sh` need `sudo`. |
| 21:10 | `docker compose up -d --no-deps jellyfin` | image `12.4ubu2604-ls61` (digest `1c60c32d…`) |
| 21:10 | DB + code migrations | all applied; "jellyfin.db optimized successfully" |
| 21:10 | Startup | "Startup complete 0:00:13" |
| 21:10 | Version endpoint | `12.4.0`, base URL `/jellyfin` preserved |
| 21:10 | Web client | `GET /jellyfin/web/` → 200 |
| 21:10 | Hardware | FFmpeg 8.1.3; VAAPI `/dev/dri/renderD128` = Intel iHD; Vulkan DRM interop |
| 21:13 | Transcode smoke test | `verify-jellyfin-transcoding.sh` passed (H.264 VAAPI) |
| 21:14 | Post-migration sanity | 2,815 items, user `artur`, API keys `Arr`/`Seerr`, DB 9.1 MB, no `[ERR]`/`[FTL]` |
| — | Rollback image | 10.11.11 digest still present locally |
| — | Plugin phase | **pending admin credentials** |

Notes:

- The s6 `WebRootPath ... was not found` warning is harmless; the real web root is `/usr/share/jellyfin/web` and the client serves 200.
- The required full library scan has **not** been started yet; it should run after the plugin restart so it is not interrupted.
- Rollback command if needed: stop `jellyfin`, restore the cold tar (or the 03:33 restic snapshot) over `/media/artur/STORAGE1/data/config/jellyfin`, revert the compose image pin to `sha256:c123ef2f82195e377d8ca3df275f13f9dfa5c6e61b195958662b42b5e54362ab`, start.

---

## Appendix A — exact references

- Jellyfin 12.0 release notes: <https://jellyfin.org/posts/jellyfin-release-12.0/>
- Jellyfin 12.4 release: <https://github.com/jellyfin/jellyfin/releases/tag/v12.4>
- Intro Skipper: <https://github.com/intro-skipper/intro-skipper> · manifest `https://intro-skipper.org/manifest.json`
- File Transformation: <https://github.com/IAmParadox27/jellyfin-plugin-file-transformation> · manifest `https://www.iamparadox.dev/jellyfin/plugins/manifest.json`
- Media Bar: <https://github.com/IAmParadox27/jellyfin-plugin-media-bar> (v3.0.2.0)
- Media Bar Enhanced: <https://github.com/CodeDevMLH/jellyfin-plugin-media-bar-enhanced> (v3.12.0.0, 10.11 ABI)
- Nebula: <https://github.com/nemesbak/jellyfin-nebula>

## Appendix B — API shapes used by the rollout

Authenticate (loopback only, session token, no password storage):

```
POST /Users/AuthenticateByName
{"Username": "artur", "Pw": "<password>"}
→ { "AccessToken": "...", "User": { "Id": "..." } }
```

Then, with `Authorization: MediaBrowser Token="<token>"`:

```
POST /Repositories            {"Name": "...", "Url": "...", "Enabled": true}
GET  /Packages                # resolve package Id by Name
POST /Packages/Installed/{packageId}?version={version}
POST /System/Restart
POST /Library/Refresh
GET  /ScheduledTasks          # find the Intro Skipper analysis task
POST /ScheduledTasks/Running/{taskId}
```

The script resolving package IDs by name (not hard-coded GUIDs) is the safest approach, since plugin GUIDs are not human-readable.
