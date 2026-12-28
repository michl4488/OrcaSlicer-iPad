# SPDX-License-Identifier: AGPL-3.0-only
# Adapted from OrcaPad Distribution/sim-screenshots.sh, (c) 2026 OrcaPad contributors.
"""Select an available iPad runtime and index the images actually captured."""
import hashlib
import json
from pathlib import Path
import re
import struct
import sys

SCREENS = ("home", "prepare", "preview", "machine", "filament", "preferences", "pencil-tools", "dark-home")


def select(runtimes):
    def version(runtime):
        return tuple(map(int, re.findall(r"\d+", runtime["version"])))

    for runtime in sorted(runtimes, key=version, reverse=True):
        if not runtime.get("isAvailable") or ".SimRuntime.iOS-" not in runtime["identifier"] or version(runtime) < (17,):
            continue
        devices = runtime.get("supportedDeviceTypes", [])
        for prefix in ("iPad Pro 11-inch", "iPad Pro", "iPad"):
            candidates = [d for d in devices if d["name"].startswith(prefix)]
            if candidates:
                device = max(candidates, key=lambda d: d["name"])
                return device["identifier"], runtime["identifier"], device["name"], runtime["name"]
    raise ValueError("No available iOS 17+ runtime with an iPad device type")


def inventory(folder):
    rows, missing = [], []
    for name in SCREENS:
        path = folder / (name + ".png")
        if not path.is_file():
            missing.append(name)
            continue
        data = path.read_bytes()
        if (data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR" or
                data[-8:] != b"IEND\xaeB\x60\x82" or len(data) < 32):
            raise ValueError(f"Invalid PNG: {path.name}")
        width, height = struct.unpack(">II", data[16:24])
        if min(width, height) < 600:
            raise ValueError(f"Unexpected iPad screenshot size: {width} x {height}")
        rows.append(f"{path.name} {width}x{height} {hashlib.sha256(data).hexdigest()}")
    (folder / "screens.txt").write_text("\n".join(rows) + "\nMissing: " + (", ".join(missing) or "none") + "\n")
    if missing:
        raise ValueError("Missing simulator captures: " + ", ".join(missing))
    if (folder / "home.png").read_bytes() == (folder / "dark-home.png").read_bytes():
        raise ValueError("Light and dark Home captures are identical")
    if not all((folder / (key + ".txt")).read_text().strip() for key in ("metal", "layers")):
        raise ValueError("Missing Metal or layer navigation evidence")


if __name__ == "__main__":
    if sys.argv[1] == "select":
        print(*select(json.load(sys.stdin)["runtimes"]), sep="\t")
    elif sys.argv[1] == "inventory":
        inventory(Path(sys.argv[2]))
    else:
        raise SystemExit("Expected select or inventory")
