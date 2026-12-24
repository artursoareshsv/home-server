#!/usr/bin/env python3
"""Scan the LAN for Tuya devices and write snapshot.json."""
import json
import sys

import tinytuya

devices = tinytuya.deviceScan(verbose=False, poll=False, maxretry=18)
out = {}
for ip, info in devices.items():
    out[ip] = {
        "id": info.get("gwId"),
        "product_id": info.get("productKey"),
        "version": info.get("version"),
        "name": info.get("name"),
    }

with open("snapshot.json", "w") as fh:
    json.dump(out, fh, indent=2, sort_keys=True)

for ip in sorted(out, key=lambda s: tuple(int(p) for p in s.split("."))):
    d = out[ip]
    print(f"{ip:16} {d['id'] or '?':26} {str(d['version'] or '?'):4} {d['product_id'] or ''}")

sys.stderr.write(f"{len(out)} device(s) written to snapshot.json\n")
