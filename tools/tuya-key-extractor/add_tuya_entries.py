#!/usr/bin/env python3
"""Add tuya-local config entries directly to Home Assistant's storage.

Run only while Home Assistant is stopped. Reads local keys from keys.txt and
current IPs from snapshot.json (both in /work), then appends entries to
/storage/core.config_entries, keeping a timestamped backup next to it.
"""
import argparse
import json
import os
import pathlib
import sys
import uuid
from datetime import datetime, timezone

WORK = pathlib.Path("/work")

# device id -> (tuya-local config type, friendly label)
PROFILES = {
    "bf57cf03ac73a092f0tbcc": ("simple_lightdimmer", "Light dimmer"),
    "bfc45c6426e104c068iwdu": ("simple_lightdimmer", "Light dimmer"),
    "bf11d1368ed419318bsvqv": ("simple_lightdimmer", "Light dimmer"),
    "bfa79ae7286b922e3dp1d3": ("calex_s45cleare27_light", "CCT lightbulb"),
    "bf468a2eaa2f5da192axqt": ("calex_s45cleare27_light", "CCT lightbulb"),
    "bf9c327a55e1473defjhr6": ("calex_s45cleare27_light", "CCT lightbulb"),
    "bfe587f8cba9f550831vkd": ("simple_lightdimmer", "Light dimmer"),
    "bf5706e9262c1abc13s5n7": ("calex_s45cleare27_light", "CCT lightbulb"),
    # Added 2026-11-16: Entrada was re-paired (new device id) and Escada is new.
    "bf8dd7d679d79040acaj3g": ("calex_s45cleare27_light", "CCT lightbulb"),
    "bfc609bb831e42c7d5qzal": ("calex_s45cleare27_light", "CCT lightbulb"),
}


def load_keys():
    records, cur = {}, {}
    for line in (WORK / "keys.txt").read_text(errors="replace").splitlines():
        if line.startswith("device name:"):
            cur = {"name": line.split(":", 1)[1].strip()}
        elif line.startswith("device id:"):
            cur["id"] = line.split(":", 1)[1].strip()
        elif line.startswith("local key:"):
            cur["key"] = line.split(":", 1)[1].strip()
            if cur.get("id"):
                records[cur["id"]] = cur
            cur = {}
    return records


def load_snapshot():
    snap = json.loads((WORK / "snapshot.json").read_text())
    return {v["id"]: {"ip": ip, **v} for ip, v in snap.items()}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--file", required=True, help="path to core.config_entries")
    ap.add_argument("devices", nargs="+", help="device names or device ids")
    args = ap.parse_args()

    keys = load_keys()
    snap = load_snapshot()
    path = pathlib.Path(args.file)
    store = json.loads(path.read_text())
    entries = store["data"]["entries"]
    existing = {e.get("unique_id") for e in entries}

    by_name = {r["name"].lower(): r for r in keys.values()}
    now = datetime.now(timezone.utc).isoformat()

    added = []
    for want in args.devices:
        rec = keys.get(want) or by_name.get(want.lower())
        if not rec:
            print(f"ERROR: no key record for {want!r}", file=sys.stderr)
            return 1
        dev_id = rec["id"]
        if dev_id in existing:
            print(f"skip: {rec['name']} already configured")
            continue
        info = snap.get(dev_id)
        if not info:
            print(f"ERROR: {rec['name']} is not in snapshot.json (offline?)", file=sys.stderr)
            return 1
        if dev_id not in PROFILES:
            print(f"ERROR: no profile mapping for {dev_id}", file=sys.stderr)
            return 1
        config_type, label = PROFILES[dev_id]
        proto = info["version"]
        # tuya-local treats plain 3.5 as "device22 detection off", which some
        # v3.5 LEDVANCE devices reject with error 904. 3.52 means 3.5 with
        # auto-detection enabled, which is what tinytuya uses by default.
        if proto == 3.5:
            proto = 3.52
        entry = {
            "created_at": now,
            "data": {
                "device_id": dev_id,
                "host": info["ip"],
                "local_key": rec["key"],
                "protocol_version": proto,
                "poll_only": False,
                "type": config_type,
            },
            "disabled_by": None,
            "discovery_keys": {},
            "domain": "tuya_local",
            "entry_id": uuid.uuid4().hex,
            "minor_version": 25,
            "modified_at": now,
            "options": {},
            "pref_disable_new_entities": False,
            "pref_disable_polling": False,
            "source": "user",
            "subentries": [],
            "title": rec["name"],
            "unique_id": dev_id,
            "version": 13,
        }
        entries.append(entry)
        existing.add(dev_id)
        added.append((rec["name"], dev_id, info["ip"], proto, label))

    if not added:
        print("nothing to add")
        return 0

    backup = path.with_name(path.name + ".bak-" + datetime.now().strftime("%Y%m%d-%H%M%S"))
    backup.write_text(path.read_text())
    os.chmod(backup, 0o600)

    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(store, indent=2) + "\n")
    os.chmod(tmp, 0o644)
    os.replace(tmp, path)

    print(f"backup: {backup}")
    for name, dev_id, ip, ver, label in added:
        print(f"added: {name:22} {dev_id}  {ip:14} v{ver}  {label}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
