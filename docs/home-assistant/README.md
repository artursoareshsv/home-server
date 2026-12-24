# Home Assistant Stack

Self-hosted [Home Assistant](https://www.home-assistant.io/) in Docker, with an
MQTT broker and a Matter controller, connected to the Caddy reverse proxy and
Cloudflare Tunnel in the `home-server` edge stack.

It is its own Compose project (`compose/assistant/`) but is started and stopped
by the `home-server` Makefile together with the other stacks. It reuses the
edge stack's Caddy container for the LAN hostname and remote access.

## What this creates

| Service | Container | Purpose |
| --- | --- | --- |
| Home Assistant | `homeassistant` | Smart-home hub and web UI on port `8123` |
| Eclipse Mosquitto | `mosquitto` | MQTT broker on port `1883` for ESPHome, Tasmota, Zigbee2MQTT, etc. |
| Matter.js Server | `matter-server` | Matter controller on `127.0.0.1:5580` for the Matter integration |

Home Assistant uses **host networking** so it can discover devices on the LAN
with mDNS/SSDP and talk to local devices such as LG TVs. The configuration is
stored on the existing storage disk:

```text
/media/artur/STORAGE/data/config/homeassistant
/media/artur/STORAGE/data/config/mosquitto
/media/artur/STORAGE/data/config/matter-server
```

Because that lives under `/media/artur/STORAGE/data/config`, the `home-server`
Restic backup includes it. `make down` now stops Home Assistant together with
the other stacks, so the main backup gives the recorder database a consistent
snapshot without a separate backup timer.

## Prerequisites

- Docker and the Docker Compose plugin (already installed by the `home-server`
  setup).
- The `home-server` edge stack running, because Caddy and the Cloudflare Tunnel
  live there.
- A Cloudflare Tunnel public hostname for Home Assistant, for example
  `ha.areslab.com.br`.

## Install

```bash
cd /home/artur/workspace/home-server
./scripts/setup-home-assistant.sh
```

The stack is also included in `make up`. The Caddy routes and host-gateway
mapping are in the edge stack (`compose/edge/compose.yaml`); apply them with:

```bash
cd /home/artur/workspace/home-server
docker compose --env-file .env -f compose/edge/compose.yaml up -d caddy
```

On first run the setup script:

- creates `.env` with a generated MQTT password and mode `600`
- creates the config directories on `STORAGE`
- seeds `configuration.yaml`, `automations.yaml`, `scripts.yaml`, and
  `scenes.yaml` if they do not exist
- generates the Mosquitto password file
- pulls the pinned images and starts both containers

To choose your own MQTT password, create `.env` before running:

```bash
cd /home/artur/workspace/home-server
cp compose/assistant/.env.example compose/assistant/.env
chmod 600 compose/assistant/.env
# edit MQTT_PASSWORD (at least 16 characters) and SERVER_IP if needed
./scripts/setup-home-assistant.sh
```

If your LAN IP or public hostname differs from the defaults, also update
`internal_url` and `external_url` in `config/configuration.yaml` (and in the
copy at `/media/artur/STORAGE/data/config/homeassistant/configuration.yaml`
after the first run), plus the Caddy and Cloudflare hostnames below.

## URLs

```text
LAN direct:    http://192.168.178.231:8123
LAN via Caddy: http://homeassistant.home/
Remote:        https://ha.areslab.com.br/
Short link:    https://home.areslab.com.br/ha  (302 -> ha.areslab.com.br)
MQTT:          192.168.178.231:1883
Matter server: ws://127.0.0.1:5580/ws  (dashboard http://127.0.0.1:5580/)
```

Home Assistant cannot be served from a URL subpath (upstream limitation,
`home-assistant/core#21113`): its frontend, auth callbacks and
`/api/websocket` all assume they own the root path. The media stack's Caddy
therefore redirects `/ha` and `/ha/...` on `home.areslab.com.br` to the
dedicated hostname, keeping the remainder of the path, so
`home.areslab.com.br/ha/lovelace/0` lands on `ha.areslab.com.br/lovelace/0`.

Open the LAN URL first and complete onboarding. Create a strong owner password
and enable multi-factor authentication. (This stack has already been onboarded;
the owner account exists.)

## Cloudflare Tunnel and Caddy

The tunnel is managed in the Cloudflare Zero Trust dashboard and points public
hostnames at `http://caddy:80`. `ha.areslab.com.br` is already published. To
recreate it (or add another hostname):

1. Zero Trust → Networks → Tunnels → your tunnel → **Public Hostname** → **Add**.
2. Subdomain: `ha`; Domain: `areslab.com.br`.
3. Service: `HTTP` → `caddy:80`.
4. Save, then open `https://ha.areslab.com.br/`.

The matching Caddy routes are already in `home-server/Caddyfile`:

```caddyfile
http://homeassistant.home {
	reverse_proxy host.docker.internal:8123
}

http://ha.areslab.com.br {
	reverse_proxy host.docker.internal:8123 {
		header_up X-Forwarded-Proto https
	}
}
```

The same Caddyfile also redirects the short `/ha` path on the media host:

```caddyfile
redir /ha https://ha.areslab.com.br/ 302
handle_path /ha/* {
	redir https://ha.areslab.com.br{uri} 302
}
```

Caddy needs `host.docker.internal` to reach Home Assistant's host-network port.
That mapping is added to the `caddy` service in `home-server/compose/edge/compose.yaml`.
If you recreate Caddy, restart it:

```bash
cd /home/artur/workspace/home-server
docker compose --env-file .env -f compose/edge/compose.yaml up -d caddy
```

### Protect the public hostname

Home Assistant has its own login, but an extra Cloudflare Access policy is
strongly recommended for a service exposed to the internet:

1. Zero Trust → Access → Applications → **Add an application** → Self-hosted.
2. Application domain: `ha.areslab.com.br`.
3. Add a policy that allows only your email address (or your identity provider
   group), using a one-time PIN or SSO.
4. Test in a private browser window.

Do not forward port `8123` on your router. Remote access should go through the
tunnel only.

If you use the Home Assistant mobile app remotely, Cloudflare Access can block
its API calls. Either add a Cloudflare Access service token to the app or use a
separate hostname/policy for the app.

### Local DNS

`homeassistant.home` is added to the Pi-hole DNS records and `/etc/hosts` by
`setup-and-start.sh`. Rerun it once:

```bash
cd /home/artur/workspace/home-server
./setup-and-start.sh
```

Or add the record manually in Pi-hole: `192.168.178.231 homeassistant.home`.

## Add the MQTT broker to Home Assistant

Mosquitto is running, but Home Assistant does not connect to it automatically.

1. Settings → Devices & Services → **Add Integration** → **MQTT**.
2. Broker: `127.0.0.1`; Port: `1883`.
3. Username and password: the `MQTT_USER` and `MQTT_PASSWORD` values in
   `compose/assistant/.env`.
4. Leave the remaining options at their defaults and submit.

Check the broker from the host:

```bash
docker logs mosquitto --tail=50
```

Port `1883` is published on the host so LAN devices such as Tasmota and ESPHome
can connect. Anonymous access is disabled; the broker requires the credentials
in `.env`.

## Device integrations

Home Assistant supports many devices natively; some need a custom integration
from the built-in **Marketplace**. Prefer local protocols (Matter, Zigbee,
HomeKit, local APIs) over vendor clouds where possible, because cloud APIs can
change without notice.

| Device | Address | Integration | Status / what it needs |
| --- | --- | --- | --- |
| tado heating (bridge + 6 zones, 7 TRVs) | `192.168.2.2` | **tado** via HomeKit Controller | **Already configured.** 85 entities, paired locally, no cloud login. |
| LG webOS TV | `192.168.2.22` | **LG webOS TV** | Local. Add it, then accept the pairing prompt on the TV. |
| Apple TV "Living Room" (AppleTV14,1) | `192.168.2.54` | **Apple TV** | Local. Enter the PIN shown on the TV. |
| Enphase Envoy gateway | `192.168.2.1` | **Enphase Envoy** | Local API. Needs the installer password or an Enphase cloud token. |
| Siemens dishwasher SN63HX60AN | `192.168.2.3` | **Home Connect** | Cloud. Needs a Home Connect account and a developer app at `developer.home-connect.com`. |
| LEDVANCE Tuya lights (9 configured) | `.4 .7 .9 .10 .11 .15 .23 .144 .145` | **tuya-local** (Marketplace) | Local control after extracting each local key. **New bulbs must be onboarded manually** — see the LEDVANCE note below. |
| LG washing machine | `192.168.2.17` | **LG ThinQ** (Marketplace) | Cloud. Needs an LG account; status only on most models. |
| Roborock vacuum | `192.168.2.122` | **Roborock** | Cloud login (email + code). |
| PlayStation 5 | `192.168.2.36` | **PlayStation Network** | Cloud. Needs a PSN login. |
| Eufy camera / NVR | `192.168.2.21` | **Eufy Security** (Marketplace) or **Generic Camera** | RTSP (554) is open. Cloud account for Eufy, or camera credentials for a plain RTSP stream. |
| Echo Dots | `192.168.2.8`, `192.168.2.41` | **Alexa Media Player** (Marketplace) | Cloud. Needs an Amazon login with 2FA. They advertise Matter as controllers, not as accessories, so they cannot be commissioned into HA. |
| Xiaomi devices | cloud | **Xiaomi Home** (official, installed) | **Installed, awaiting account login.** See the Xiaomi note below — the other integration with the same name is the broken one. |
| Yeelight lights | — | **Yeelight** | **Not visible on the LAN.** Power them on and enable "LAN control" in the Yeelight app; they should appear automatically. |

Unidentified but present: `.6` (FN-LINK Wi-Fi module), `.63` (Tuya firmware,
product `jIRwsT5yLPJO41Po`, not in the LEDVANCE account) and `.140` (Ai-Thinker
ESP module). These are probably appliance modules; identify them by switching
an appliance off/on and watching which address disappears.

### Xiaomi: two integrations share the name "Xiaomi Home"

There are two integrations with the identical display name **Xiaomi Home**,
and only one of them can log in to a Xiaomi account in 2026:

| | Built-in `xiaomi_miio` | Official `xiaomi_home` |
| --- | --- | --- |
| Source | Home Assistant core | Marketplace, `XiaoMi/ha_xiaomi_home` |
| Login | Username + password + region form | OAuth: "Click here to log in" |
| Works? | **No.** Xiaomi added CAPTCHA + email 2FA to that password endpoint in 2025; core's login was never fixed. Fails with "Could not log in to Xiaomi Home, check the credentials." | Yes, the browser flow handles 2FA. |

The official one is installed here:

```text
/media/artur/STORAGE/data/config/homeassistant/custom_components/xiaomi_home
```

It is a custom component, so it lives in the data directory (not this repo) and
is copied in at a pinned release tag, `v0.5.0`, matching the deliberate-update
policy used for the container images. To update, clone a newer tag and replace
the directory, then restart:

```bash
cd /tmp/opencode && rm -rf ha_xiaomi_home
git clone --depth 1 --branch v0.5.0 https://github.com/XiaoMi/ha_xiaomi_home.git ha_xiaomi_home
docker cp ha_xiaomi_home/custom_components/xiaomi_home homeassistant:/config/custom_components/xiaomi_home.new
docker exec homeassistant sh -c 'rm -rf /config/custom_components/xiaomi_home \
  && mv /config/custom_components/xiaomi_home.new /config/custom_components/xiaomi_home'
docker restart homeassistant
```

To connect the account:

1. Settings → Devices & services → **Add integration** → search `Xiaomi Home`.
   Two results appear. Pick the one whose next screen has **region**, **language**
   and a **"Click here to log in"** link. If it asks for username and password,
   that is the broken core integration — go back.
2. Region: **Europe**. Click the login link and sign in in the browser,
   including the 2FA prompt, then pick the home and the devices to import.
3. Do this in a normal desktop browser at `http://192.168.178.231:8123`, not in the
   companion app (its webview breaks the Xiaomi login page). If a Cloudflare
   Access policy is in front of `ha.areslab.com.br`, use the LAN URL so the
   OAuth callback is not blocked.
4. **Expect the callback to land on `http://homeassistant.local:8123` and fail.**
   That hostname is hardcoded in the integration (`miot/const.py`,
   `OAUTH_REDIRECT_URL`) because it is registered in Xiaomi's OAuth 2.0 service,
   so it cannot be changed without Xiaomi's cooperation — and this stack
   publishes `homeassistant.home`, not `homeassistant.local`. When the browser
   shows "site can't be reached", edit the address bar: replace the host
   `homeassistant.local` with `192.168.178.231`, keeping the full path and the
   `?code=...&state=...` query string, and press Enter. Home Assistant answers
   with a "Success / close this page" page, and the setup dialog continues to
   "Select home and devices".
   This is a one-time step: the callback only matters while logging in. Token
   refreshes happen server-side against the same registered URL.
   To avoid the manual edit on other machines, add
   `192.168.178.231 homeassistant.local` to the browser machine's hosts file
   (`/etc/hosts`, or `C:\Windows\System32\drivers\etc\hosts` on Windows).

Caveats:

- The integration is **cloud polling** unless a Xiaomi central hub gateway is
  present, and that gateway is sold only in mainland China. The integration's
  optional LAN-control mode exists but upstream explicitly recommends against
  it.
- After a successful login, account tokens and device data are written in clear
  text under `/config/.storage`. That is on `STORAGE` and therefore inside the
  Restic backups, so keep the storage disk and backup credentials protected. To
  revoke access later: Mi Home app → Profile → account page → Apps → *Xiaomi
  Home (Home Assistant Integration)* → Remove.
- If the OAuth flow ever stops working, either install **Xiaomi Miot**
  (`al-one/hass-xiaomi-miot`) from the Marketplace, or configure the built-in
  integration's manual mode with the device IP and its 32-character token.
- Abandoning the login dialog at the wrong moment leaves the flow parked in
  Home Assistant's flow manager, and the next attempt fails immediately with
  `already_in_progress`. In-progress config flows are kept in memory only (they
  do not appear in `.storage/core.config_entries`), so restarting the container
  clears them: `docker restart homeassistant`. Then start a fresh
  Add integration → Xiaomi Home.

### LEDVANCE: which generation do you have?

"LEDVANCE SMART+" is four different product lines, and they need completely
different setup:

| Variant | How Home Assistant controls it | App needed? |
| --- | --- | --- |
| Wi-Fi (Tuya firmware) | **LocalTuya** after extracting the per-device key | One-time, to obtain the key |
| Zigbee 3.0 | **ZHA** or **Zigbee2MQTT** via a coordinator | No |
| Bluetooth Mesh | Limited / experimental BLE-mesh support | LEDVANCE app for pairing |
| Matter | Native **Matter** integration | No — just the pairing code |

The LEDVANCE SMART+ app is a white-labelled **Tuya** app, and Wi-Fi SMART+
bulbs run Tuya firmware. That firmware encrypts local control with a random
key created when the bulb is paired, so Home Assistant cannot talk to it until
that key is known. The app is therefore the *source of the key*, not a
runtime dependency: once LocalTuya has the key, the bulb keeps working with
the internet down.

Two caveats:

- The LEDVANCE app cannot be linked to the Tuya IoT Platform. In practice you
  either re-pair the bulb in **Smart Life** to extract the key, or use
  `tuya-cloudcutter` on compatible firmware to remove the cloud entirely.
- `tuya-cloudcutter` only works on some chips/firmware and requires taking the
  bulb off the vendor cloud. Check the model before relying on it.

Adding a new Wi-Fi bulb is **not automatic**, because the local key is a
per-device secret:

1. Pair the bulb in the LEDVANCE app so it joins Wi-Fi.
2. Run `tools/tuya-key-extractor/keys.sh` to fetch its device id and local key.
3. Run `tools/tuya-key-extractor/scan.sh` to find its IP and protocol version.
4. Add a **Tuya Local** config entry (UI, or `add_tuya_entries.py` with HA
   stopped). `patch-discovery.sh` only follows DHCP changes for devices that are
   already configured; it does not add new ones.

If your bulbs are Zigbee or Matter, none of this applies — no Tuya account and
no cloud at all.

Do not expose `8123` on the router. The only public path is the Cloudflare
Tunnel.

### Marketplace (built in, replaces HACS)

Home Assistant 2026.11 ships a native **Marketplace** that replaces HACS. On
first start it migrated and removed the old HACS installation
automatically, which is expected — do not reinstall HACS.

- Open it at `http://192.168.178.231:8123/marketplace` (the old `/hacs` URL
  redirects there). It is also reachable from the Settings dashboard; it is
  intentionally not in the sidebar.
- Browsing and installing work without an account. Connecting GitHub
  (device-code flow, no password entered in HA) is only needed for custom
  repositories and higher API limits.
- Install LocalTuya, LG ThinQ, Eufy Security and Alexa Media Player from
  there. Xiaomi Home is already installed (see the Xiaomi note above).

### Matter and Thread

Home Assistant Container does not include add-ons, so Matter runs as a separate
**Matter.js Server** container (`matter-server`). It is part of
`compose/assistant/compose.yaml` and uses host networking so it can use IPv6
and mDNS on the LAN. Only Home Assistant consumes its WebSocket API, so the listener is
bound to `127.0.0.1:5580`.

The server stores the Matter fabric (pairing data) in
`/media/artur/STORAGE/data/config/matter-server`, which the backup script
includes.

To connect the integration the first time:

1. Open Home Assistant → **Settings** → **Devices & services** →
   **Add integration** → **Matter**.
2. Deselect the option to install the official Matter Server add-on (this
   stack is not Home Assistant OS) and submit.
3. Enter the server URL: `ws://127.0.0.1:5580/ws`.
4. Submit. The integration connects and creates the Matter hub entry.

Then commission a device from the **Home Assistant Companion app**
(Settings → Connectivity → Matter → **Add device**). Commissioning needs a
phone with Bluetooth; Home Assistant exposes its own Bluetooth adapter to the
Matter server through the server's `/ble` proxy endpoint (enabled with
`BLE_PROXY=true`).

IPv6 must stay enabled on the host (`/proc/sys/net/ipv6/conf/all/disable_ipv6`
must be `0`). Matter devices use IPv6 even when they also have IPv4 addresses,
and mDNS discovery does not work through a bridge network.

**Thread devices** additionally need a Thread border router (Apple TV 4K,
HomePod, Nest Hub, or an OpenThread Border Router). The existing Apple TV can
act as one. Home Assistant's **Thread** integration can import the Thread
credentials from a border router; once that is done, Matter-over-Thread
commissioning works the same way. A standalone Home Assistant Container cannot
run the OpenThread Border Router add-on itself.

Verify the server from the host:

```bash
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml ps matter-server
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml logs --tail=100 matter-server
curl -fsS http://127.0.0.1:5580/ >/dev/null && echo "Matter server is responding"
```

The server binds only to localhost, so do not expose port `5580` in the
router or Cloudflare Tunnel.

### Zigbee or Z-Wave

No USB coordinator is configured yet. When you add one, give the container
access to the device (for example `/dev/ttyUSB0`) and either use ZHA or run
Zigbee2MQTT and point it at this Mosquitto broker. Z-Wave JS runs as its own
container.

### Bluetooth

Bluetooth is enabled: the container mounts the host D-Bus socket
(`/run/dbus:/run/dbus:ro`) and uses host networking, so it sees the onboard
adapter (`hci0`, `18:56:80:A4:79:13`). This lets HA pick up BLE sensors and
Bluetooth-based device pairing. If you later move the stack to a machine
without an adapter, remove that mount and the auto-discovered Bluetooth
integration, otherwise the log fills with `bleak`/BlueZ errors.

## Updating

Images are pinned by tag and digest. To upgrade:

1. Pick the new Home Assistant release and read its release notes.
2. Update the image tag and digest in `compose/assistant/compose.yaml`.
3. Validate and deploy:

```bash
cd /home/artur/workspace/home-server
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml config --quiet
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml pull
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml up -d
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml ps
```

Home Assistant creates a backup before major version upgrades when you use its
built-in backup feature. Keep using it in addition to Restic.

## Backups

The main `home-server/backup.sh` now covers this stack too: it runs `make down`
(stopping Home Assistant, Mosquitto, and Matter first), backs up all of
`${DATA_ROOT}/config` plus `compose/assistant/` and `scripts/`, and brings all
stacks back with `make up`. The separate Home Assistant backup timer is no
longer needed.

Restore by restoring the `homeassistant`, `mosquitto`, and `matter-server`
directories from Restic, then starting the stacks again:

```bash
cd /home/artur/workspace/home-server
make down
# restore with: sudo restic restore <snapshot> --target /
make up
```

## Useful commands

```bash
cd /home/artur/workspace/home-server

docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml ps
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml logs --tail=100 homeassistant
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml logs --tail=100 mosquitto
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml logs --tail=100 matter-server
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml restart homeassistant
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml restart matter-server
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml down
./scripts/setup-home-assistant.sh
```

Check the Home Assistant configuration before a restart:

```bash
docker exec homeassistant python -m homeassistant --script check_config -c /config
```

## Security checklist

- Use a unique Home Assistant owner password and enable TOTP two-factor auth.
- Put a Cloudflare Access policy in front of `ha.areslab.com.br`.
- Keep port `8123` closed on the router; use the tunnel.
- Keep `.env` at mode `600` and never commit it.
- Review Marketplace custom integrations before installing them.
- Update Home Assistant and the custom integrations regularly.

## Troubleshooting

**`http://192.168.178.231:8123` does not open**

```bash
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml ps
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml logs --tail=100 homeassistant
ss -ltnp | grep 8123
```

Port `8123` must not be used by another process. Home Assistant can take a
minute to start on the first run.

**Caddy returns 502 for `homeassistant.home`**

Confirm Caddy can reach the host gateway:

```bash
docker exec caddy wget -qO- http://host.docker.internal:8123/manifest.json | head
```

If that fails, check that the `extra_hosts` entry is present in
`compose/edge/compose.yaml` and recreate Caddy.

**Login redirects or websocket errors through the proxy**

Check the trusted proxies in the UI under **Settings > System > Network**
(HTTP integration settings). They must include the Docker bridge range
(`172.16.0.0/12`), `127.0.0.1`, and `::1`. Restart the container after changing
them.

Do not add an `http:` block to `configuration.yaml`. Home Assistant 2026.11
migrated HTTP configuration to `.storage/http` and ignores YAML from then on;
a leftover block raises a recurring repair warning.

**Mosquitto is unhealthy**

```bash
docker logs mosquitto --tail=100
sudo ls -l /media/artur/STORAGE/data/config/mosquitto/passwd
```

The password file must exist before the container starts. Delete it and rerun
`./scripts/setup-home-assistant.sh` to regenerate it if you need to reset the MQTT password.

**A cloud device integration stopped working**

Vendor APIs change. Check the integration's documentation and Home Assistant
release notes. Prefer a local protocol or a supported hub where possible.

**Matter integration cannot connect to the server**

```bash
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml ps matter-server
docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml logs --tail=100 matter-server
curl -fsS http://127.0.0.1:5580/ >/dev/null && echo OK
```

The integration URL must be `ws://127.0.0.1:5580/ws` and Home Assistant must
use host networking (it does). If the server log reports a data-directory
permission error, fix ownership:

```bash
sudo chown -R 1000:1000 /media/artur/STORAGE/data/config/matter-server
cd /home/artur/workspace/home-server && docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml restart matter-server
```

**Matter devices are not discovered or commissioning fails**

Confirm IPv6 is enabled and that the host and the devices are on the same LAN
(no VLAN isolation or client isolation on the access point). mDNS must pass
between the host and the devices. BLE commissioning also requires the
Bluetooth integration to be working in Home Assistant.

## Files

```text
home-server/
├── compose/assistant/
│   ├── compose.yaml             # Home Assistant, Mosquitto, Matter server
│   ├── mosquitto.conf
│   ├── .env.example
│   └── config/                  # seed files copied on first run
│       ├── configuration.yaml
│       ├── automations.yaml
│       ├── scripts.yaml
│       └── scenes.yaml
├── scripts/setup-home-assistant.sh
└── docs/home-assistant/README.md
```
