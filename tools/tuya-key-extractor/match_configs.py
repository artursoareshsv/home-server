#!/usr/bin/env python3
"""Probe each device's DPS and rank tuya-local device profiles."""
import json
import os
import sys

import tinytuya

sys.path.insert(0, "/config")
from custom_components.tuya_local.helpers.device_config import possible_matches

devices = json.load(open(os.environ.get("PROBE_INPUT", "/tmp/probe-input.json")))

for dev in devices:
    print("=" * 78)
    print(f"{dev['name']}  {dev['id']}  {dev['ip']}  v{dev['version']}  {dev['product_id']}")
    try:
        d = tinytuya.Device(dev["id"], dev["ip"], dev["key"], version=dev["version"])
        d.set_socketTimeout(6)
        d.set_socketPersistent(False)
        status = d.status()
        dps = status.get("dps") or {}
    except Exception as exc:  # noqa: BLE001
        print(f"  probe failed: {type(exc).__name__}: {exc}")
        continue
    finally:
        try:
            d.close()
        except Exception:  # noqa: BLE001
            pass

    print(f"  dps keys: {sorted(dps, key=lambda k: int(k))}")
    print("  top matches:")
    ranked = []
    for cfg in possible_matches(dps, [dev["product_id"]]):
        ranked.append((cfg.match_quality(dps, [dev["product_id"]]), cfg.config_type, cfg.name))
    ranked.sort(reverse=True)
    for quality, ctype, name in ranked[:4]:
        print(f"    {quality:>3}%  {ctype:32} {name}")
    if not ranked:
        print("    (no config matched)")
