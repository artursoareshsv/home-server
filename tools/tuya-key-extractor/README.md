# LEDVANCE local-key extractor

Runs [FlagX's `print-local-keys.py`](https://github.com/FlagX/ha-ledvance-tuya-resync-localkey)
in a disposable Python container. It logs into the LEDVANCE SMART+ app backend
with your normal app account and prints each device's **device ID** and
**local key** for use with [tuya-local](https://github.com/make-all/tuya-local).

## Use

```bash
cp .env.example .env
# edit .env with your LEDVANCE app email + password
chmod +x keys.sh scan.sh
./keys.sh
```

`keys.sh` runs the extractor non-interactively, prints the keys, and saves them
to `keys.txt` (mode 600). Output looks like:

```
device name:  LDV SMART+ ...
device id:    bfaba27ce1d00f4...
local key:    (m6|!exX5...
```

Save those values somewhere private; the local key is a device secret.

## Map the keys to IPs

`./scan.sh` scans the LAN and writes `snapshot.json` with each device's current
IP, product id and protocol version. `device-map.txt` is the human-readable
result: it matches the **device id** in `keys.txt` to an IP, recommends a
tuya-local profile, and notes the key's line number. `devices-scan.txt` is the
original 2026-11-12 snapshot.

No DHCP reservations are needed — see the next section.

## Dynamic IPs (no DHCP reservations)

tuya-local 2026.10.0 includes an automatic sweep that relocates an *unavailable*
device when its DHCP address changes, but upstream temporarily disabled it after
issue #5713. `patch-discovery.sh` re-enables it with two safety checks:

- the discovered address must be inside the LAN subnet (`192.168.178.0/24`), and
- the device must accept a TCP connection on port 6668.

The sweep only runs for devices that are not returning state, at most once per
60 seconds. Healthy devices generate no scan traffic.

```bash
./patch-discovery.sh                 # apply + restart HA
./patch-discovery.sh --no-restart    # apply only
```

It is idempotent and safe to re-run. **Re-run it after every tuya-local update**
(or use `update-tuya-local.sh`, which does this automatically).

To use a different LAN, pass `TUYA_LOCAL_LAN_SUBNET=10.0.0.0/24 ./patch-discovery.sh`.

## tuya-local in Home Assistant

This repo also contains `update-tuya-local.sh`, which installs a pinned
tuya-local release into the running `homeassistant` Docker container:

```bash
./update-tuya-local.sh 2026.10.0
```

It replaces `/config/custom_components/tuya_local`, re-applies the dynamic-IP
patch, and restarts Home Assistant.

## Current Home Assistant setup (2026-11-16)

Nine devices are configured and live. One more is in the LEDVANCE account but
was not on the LAN, so it is not added yet:

| Group | Profile | Devices |
|---|---|---|
| Tunable white (DP 23) | `calex_s45cleare27_light` (CCT lightbulb) | Sala, Led cozinha, Sala de jantar 1, Entrada, Escada |
| Dimmable white (no DP 23) | `simple_lightdimmer` (Light dimmer) | Sala de jantar 2/3, Spot light cozinha 1/2 |
| Not added, offline | `calex_s45cleare27_light` | Bathroom |

On 2026-11-16, **Entrada** was re-paired and got a new device id
(`bf8dd7d679d79040acaj3g`), and **Escada** was added
(`bfc609bb831e42c7d5qzal`). Both probe as CCT lights.

`192.168.2.63` (`bf129a22b027542b52lk3o`, product `jIRwsT5yLPJO41Po`) is a Tuya
device on the LAN but is **not in the LEDVANCE account**, so its key cannot be
extracted here; it is still unconfigured.

None of the devices expose DP 24, so none support RGB colour. The two v3.5
spotlights store `3.52` rather than `3.5` in HA: `3.52` means "3.5 with
device22 auto-detect", which those devices require (plain `3.5` returns Tuya
error 904).

### Helper scripts

- `scan_devices.py` — LAN scan used by `scan.sh`; writes `snapshot.json`.
- `print-schema.py` — logs into the LEDVANCE API and prints each device's DPS
  schema (run inside the extractor image).
- `match_configs.py` — probes a device and ranks tuya-local profiles by match
  quality (run inside the HA container).
- `build_probe_input.py` — joins `keys.txt` and `snapshot.json` for the probe.
- `add_tuya_entries.py` — adds config entries directly to HA's
  `.storage/core.config_entries`; run **only while HA is stopped**.

## Notes

- **New bulbs are not auto-discovered or auto-added.** Run the extractor, scan
  the LAN, then add a `tuya_local` config entry per bulb (UI or
  `add_tuya_entries.py`). `patch-discovery.sh` only relocates devices that are
  already configured.
- The local key **changes every time you re-pair/reset** the device. Re-run this
  script and update tuya-local if control stops working after a reset.
- The script is EU-endpoint based (`a1.tuyaeu.com`). If login fails, check
  `repo/pyscript_modules/tuya/const.py`:
  - `TUYA_COUNTRY_CODE` defaults to `43` (Austria). For the Netherlands use `31`.
  - For Sylvania, uncomment the Sylvania client ID/secret in that file.
- `.env` holds your password in plain text. Keep it private and never commit it
  (it is already in `.gitignore`).
- This only reads device info from LEDVANCE's API; it does not change your
  devices or account.
