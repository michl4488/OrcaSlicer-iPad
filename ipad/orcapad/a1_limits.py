# SPDX-License-Identifier: AGPL-3.0-only
"""Offline reference checks for the pinned A1 0.4 normal mode, not a firmware emulator."""
import math
import re

# BBL machine inheritance: fdm_machine_common -> fdm_bbl_3dp_001_common -> A1.
LIMITS = {
    "M201": dict(X=12000, Y=12000, Z=1500, E=5000),
    "M203": dict(X=500, Y=500, Z=30, E=30),
    "M204": dict(P=12000, R=5000, T=9000, S=12000),
}
FIELDS = {"P": "extruding", "R": "retracting", "T": "travel", "S": "extruding"}
AREA = "0x0,256x0,256x256,0x256"


def field(code, axis):
    prefix = "machine_max_speed_" if code == "M203" else "machine_max_acceleration_"
    return prefix + FIELDS.get(axis, axis.lower())


class A1Limits:
    def __init__(self):
        self.issues = {}
        self.seen = set()

    def observe(self, opcode, args, line, section):
        # M201.2 is a separate Bambu command.
        if opcode == "M201.2":
            return
        if opcode not in LIMITS:
            if opcode.startswith(tuple(LIMITS)):
                self.issues.setdefault("unparsed_limit", dict(line=line, section=section))
            return
        seen = set()
        for arg in args:
            axis = arg[0].upper()
            if (axis not in LIMITS[opcode] or axis in seen or
                    not re.fullmatch(r"[+]?(?:[0-9]+(?:[.][0-9]*)?|[.][0-9]+)", arg[1:])):
                self.issues.setdefault(opcode + "_syntax", dict(line=line, section=section))
                return
            seen.add(axis)
            self.seen.add((opcode, axis))
            value = float(arg[1:])
            limit = LIMITS[opcode][axis]
            if opcode == "M204" and axis == "S":
                # Legacy Marlin shares S between print and travel.
                limit = min(limit, LIMITS[opcode]["T"])
            if not 0 < value <= limit:
                self.issues.setdefault(opcode + "_" + axis, dict(
                    line=line, section=section, limit=limit,
                    requested=value if math.isfinite(value) else None))
        if not seen:
            self.issues.setdefault(opcode + "_syntax", dict(line=line, section=section))

    def finish(self, settings, heights):
        missing = []
        for code, axes in LIMITS.items():
            for axis, ceiling in axes.items():
                if axis == "S":
                    continue
                key = field(code, axis)
                value = settings.get(key, "").split(",")[0].strip('" ')
                if not re.fullmatch(r"[0-9]+(?:[.][0-9]+)?", value) or float(value) != ceiling:
                    self.issues[key] = dict(expected=ceiling)
                if (code, axis) not in self.seen:
                    missing.append(code + "_" + axis)
        if missing:
            self.issues["missing_limits"] = missing
        for key, expected in (("printable_area", AREA), ("bed_exclude_area", ""), ("gcode_flavor", "marlin")):
            if key not in settings or settings[key].strip('"') != expected:
                self.issues[key] = dict(expected=expected)
        if not re.fullmatch(r"256(?:[.]0+)?", settings.get("printable_height", "").strip('"')):
            self.issues["printable_height"] = dict(expected=256)
        for index, height in enumerate(heights, 1):
            if height > 256:
                self.issues["layer_height_limit"] = dict(section=index, height=height, limit=256)
                break
        return self.issues
