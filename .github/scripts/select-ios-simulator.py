#!/usr/bin/env python3
"""Print the UDID of the newest available iPhone simulator running iOS 26 or later (the post-quantum APIs need it)."""
import json
import re
import subprocess
import sys

output = subprocess.run(["xcrun", "simctl", "list", "devices", "available", "-j"],
                        check=True, capture_output=True, text=True).stdout
best = None
for runtime, devices in json.loads(output)["devices"].items():
    match = re.search(r"SimRuntime\.iOS-(\d+(?:-\d+)*)$", runtime)
    if match is None:
        continue
    version = tuple(int(part) for part in match.group(1).split("-"))
    if version[0] < 26:
        continue
    for device in devices:
        if device["name"].startswith("iPhone") and device.get("isAvailable", True):
            if best is None or version > best[0]:
                best = (version, device["udid"])
if best is None:
    sys.exit("No available iPhone simulator with iOS 26 or later")
print(best[1])
