#!/usr/bin/env python3
"""Build probe-input.json (device credentials) from keys.txt + snapshot.json."""
import json
import pathlib

recs = {}
cur = {}
for line in pathlib.Path("keys.txt").read_text(errors="replace").splitlines():
    if line.startswith("device name:"):
        cur = {"name": line.split(":", 1)[1].strip()}
    elif line.startswith("device id:"):
        cur["id"] = line.split(":", 1)[1].strip()
    elif line.startswith("local key:"):
        cur["key"] = line.split(":", 1)[1].strip()
        if cur.get("id"):
            recs[cur["id"]] = cur
        cur = {}

snap = json.load(open("snapshot.json"))
by_id = {v["id"]: (ip, v) for ip, v in snap.items()}

out = []
for dev_id, rec in recs.items():
    ip, info = by_id.get(dev_id, (None, None))
    if not ip:
        continue
    out.append(
        {
            "name": rec["name"],
            "id": dev_id,
            "ip": ip,
            "key": rec["key"],
            "version": info["version"],
            "product_id": info["product_id"],
        }
    )

pathlib.Path("probe-input.json").write_text(json.dumps(out, indent=2))
print(f"wrote probe-input.json with {len(out)} online device(s)")
