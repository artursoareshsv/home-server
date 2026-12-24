#!/usr/bin/env bash
# Re-enable tuya-local's automatic IP-relocation sweep, with a safety guard.
#
# Why: tuya-local 2026.10.0 ships an automatic 60s sweep that relocates a
# configured device when its DHCP address changes, but upstream disabled it
# after issue #5713 (a wrong host could be written in bridged-Docker setups).
# This patch re-enables it and only accepts a discovered IP that (a) is inside
# the real LAN subnet and (b) actually accepts a Tuya TCP connection on 6668.
#
# Idempotent: safe to run repeatedly. Re-run after every tuya-local update.
set -euo pipefail
cd "$(dirname "$0")"

RESTART=1
case "${1:-}" in
  --no-restart) RESTART=0 ;;
  "") ;;
  *) echo "Usage: ./patch-discovery.sh [--no-restart]" >&2; exit 1 ;;
esac

SUBNET="${TUYA_LOCAL_LAN_SUBNET:-192.168.178.0/24}"

if ! docker inspect homeassistant >/dev/null 2>&1; then
  echo "Container 'homeassistant' not found." >&2
  exit 1
fi

echo "Patching tuya-local discovery (LAN subnet: $SUBNET)..."

docker exec -i -e "PATCH_SUBNET=$SUBNET" homeassistant python - <<'PY'
import os
import pathlib
import re
import sys

path = pathlib.Path("/config/custom_components/tuya_local/discovery.py")
if not path.is_file():
    print(f"ERROR: {path} not found; is tuya-local installed?", file=sys.stderr)
    sys.exit(1)

subnet = os.environ.get("PATCH_SUBNET", "192.168.178.0/24")
text = path.read_text()

current_subnet = re.search(
    r'LAN_SUBNET = ipaddress\.ip_network\("([^"]*)"\)', text
)
if "_valid_lan_host" in text and current_subnet:
    if current_subnet.group(1) == subnet:
        print("Already patched; nothing to do.")
        sys.exit(0)
    # The LAN changed (e.g. new router); make the guard follow it.
    text = text.replace(
        current_subnet.group(0),
        f'LAN_SUBNET = ipaddress.ip_network("{subnet}")',
    )
    print(f"  updated LAN subnet: {current_subnet.group(1)} -> {subnet}")


def replace(old, new, label):
    global text
    if new in text:
        print(f"  skip (already present): {label}")
        return
    if old not in text:
        print(f"ERROR: expected text not found: {label}", file=sys.stderr)
        print(
            "Upstream discovery.py may have changed; update patch-discovery.sh.",
            file=sys.stderr,
        )
        sys.exit(1)
    text = text.replace(old, new, 1)
    print(f"  applied: {label}")


replace(
    "import logging\nfrom datetime import timedelta",
    "import ipaddress\nimport logging\nimport socket\nfrom datetime import timedelta",
    "imports",
)

replace(
    "SCAN_INTERVAL = timedelta(minutes=10)",
    "SCAN_INTERVAL = timedelta(minutes=10)\n"
    "\n"
    "# --- local patch: dynamic-IP relocation --------------------------------\n"
    "# Only trust relocated addresses on the real LAN that also accept a Tuya\n"
    "# TCP connection. This avoids the false positive from upstream issue #5713\n"
    "# (a bridged-Docker scan returning a gateway address instead of a device).\n"
    f'LAN_SUBNET = ipaddress.ip_network("{subnet}")\n'
    "TUYA_TCP_PORT = 6668",
    "LAN constants",
)

replace(
    "\n\nclass TuyaLANRediscovery:",
    "\n\n"
    "def _valid_lan_host(ip):\n"
    '    """Return True when ip is on the LAN and accepts a Tuya TCP connection."""\n'
    "    try:\n"
    "        addr = ipaddress.ip_address(ip)\n"
    "    except ValueError:\n"
    "        return False\n"
    "    if addr not in LAN_SUBNET:\n"
    "        return False\n"
    "    sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)\n"
    "    sock.settimeout(2)\n"
    "    try:\n"
    "        sock.connect((ip, TUYA_TCP_PORT))\n"
    "    except OSError:\n"
    "        return False\n"
    "    finally:\n"
    "        sock.close()\n"
    "    return True\n"
    "\n\n"
    "class TuyaLANRediscovery:",
    "reachability helper",
)

replace(
    "        # TEMPORARILY DISABLED: the sweep is a bit too aggressive and can cause\n"
    "        # incorrect IP updates if a device is temporarily unreachable, see #5713.\n"
    "        #\n"
    "        # if self._unsub_sweep is None:\n"
    "        #     self._unsub_sweep = async_track_time_interval(\n"
    "        #         self._hass, self._async_sweep, SWEEP_INTERVAL\n"
    "        #     )",
    "        # Locally re-enabled with the LAN + reachability guard above.\n"
    "        if self._unsub_sweep is None:\n"
    "            self._unsub_sweep = async_track_time_interval(\n"
    "                self._hass, self._async_sweep, SWEEP_INTERVAL\n"
    "            )",
    "enable sweep timer",
)

replace(
    "                current = {**entry.data, **entry.options}.get(CONF_HOST)\n"
    "                if ip == current:\n"
    "                    continue",
    "                current = {**entry.data, **entry.options}.get(CONF_HOST)\n"
    "                if ip == current:\n"
    "                    continue\n"
    "                if not await self._hass.async_add_executor_job(_valid_lan_host, ip):\n"
    "                    _LOGGER.warning(\n"
    '                        "%s: discovery reported %s, which is not a reachable "\n'
    '                        "device on the LAN; ignoring",\n'
    "                        entry.title,\n"
    "                        ip,\n"
    "                    )\n"
    "                    continue",
    "validate discovered IP",
)

try:
    compile(text, str(path), "exec")
except SyntaxError as err:
    print(f"ERROR: patched file does not compile: {err}", file=sys.stderr)
    sys.exit(1)

path.write_text(text)
print(f"  wrote {path}")
PY

if [ "$RESTART" -eq 1 ]; then
  echo "Restarting Home Assistant..."
  docker restart homeassistant >/dev/null
  echo "Done. The sweep now runs every 60s for unavailable devices."
else
  echo "Patched (restart skipped)."
fi
