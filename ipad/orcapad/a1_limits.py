# SPDX-License-Identifier: AGPL-3.0-only
"""Offline reference checks for the pinned A1 0.4 normal mode, not a firmware emulator."""
from hashlib import sha256
import math
import re

from a1_scripts import A1Scripts
from a1_material import A1Material
from a1_machine import A1Heaters, A1Sequences, level_area

# BBL machine inheritance: fdm_machine_common -> fdm_bbl_3dp_001_common -> A1.
LIMITS = {
    "M201": dict(X=12000, Y=12000, Z=1500, E=5000),
    "M203": dict(X=500, Y=500, Z=30, E=30),
    "M204": dict(P=12000, R=5000, T=9000, S=12000),
}
FIELDS = {"P": "extruding", "R": "retracting", "T": "travel", "S": "extruding"}
AREA = "0x0,256x0,256x256,0x256"
# BBL/cli_config.json, applied by OrcaSlicer.cpp on printer changes.
CLI_REDUCTIONS = {"x": 6000, "y": 6000, "travel": 6000}


def field(code, axis):
    prefix = "machine_max_speed_" if code == "M203" else "machine_max_acceleration_"
    return prefix + FIELDS.get(axis, axis.lower())


class A1Progress:
    """Normal-mode progress and one-based A1 layer notices for a single plate."""

    def __init__(self, issues):
        self.issues = issues
        self.layers = self.updates = 0
        self.last = None
        self.first_minutes = None
        self.moves = 0
        self.events = []
        self.truncated = False

    def observe(self, args, line, section):
        at = dict(line=line, section=section)
        fields = {}
        for arg in args:
            key = arg[0].upper()
            if key in fields or not re.fullmatch(r"[PRLprl][0-9]{1,9}", arg):
                self.issues.setdefault("M73_syntax", at)
                return
            fields[key] = int(arg[1:])
        if fields.keys() == {"L"}:
            self.layers += 1
            if fields["L"] != section or section != self.layers:
                self.issues.setdefault("M73_layer", at)
        elif fields.keys() == {"P", "R"}:
            percent, remaining = fields["P"], fields["R"]
            if self.last is None:
                self.first_minutes = remaining
                if percent != 0:
                    self.issues.setdefault("M73_start", at)
            elif percent < self.last[0] or remaining > self.last[1]:
                self.issues.setdefault("M73_regression", at)
            if percent > 100 or (percent == 100 and remaining != 0):
                self.issues.setdefault("M73_range", at)
            self.last = percent, remaining
            self.updates += 1
            # Bound diagnostic storage independently of file size. Continue auditing
            # the full stream even for files with excessive progress updates.
            if len(self.events) < 4096:
                self.events.append((section, self.moves, percent, remaining, line))
            else:
                self.truncated = True
        else:
            self.issues.setdefault("M73_syntax", at)

    def finish(self, settings, layers):
        if settings.get("disable_m73") == "1":
            if self.updates:
                self.issues["M73_disabled"] = True
            # Disabling P/R updates does not remove layer notices in every template.
            if self.layers and self.layers != layers:
                self.issues["M73_incomplete"] = True
        elif self.last != (100, 0) or self.layers != layers:
            self.issues["M73_incomplete"] = True
        return dict(layer_notices=self.layers, updates=self.updates, initial_minutes=self.first_minutes)


class A1Limits:
    def __init__(self, machine=None):
        self.issues = {}
        self.xy = ObjectXY(self.issues)
        self.scripts = A1Scripts(self.issues, machine["time_lapse_gcode"] if machine is not None else None)
        self.sequences = A1Sequences(self.issues, machine) if machine is not None else None
        self.material = A1Material(self.issues)
        self.heaters = A1Heaters(self.issues)
        self.seen = set()
        self.progress = A1Progress(self.issues)
        self.leveling = None
        self.streams = {name: sha256() for name in ("M73", "M201", "M204", "other")}
        self.peaks = {}
        self.initial = {}
        self.started = False
        self.declared = {}

    def marker(self, text, line, heights):
        self.xy.marker(text, line, len(heights))
        if text == "; SKIPPABLE_START":
            if not self.xy.absolute or not self.xy.mm:
                self.issues.setdefault("script_coordinate_mode", dict(line=line, section=len(heights)))
            self.scripts.begin(line, len(heights), heights[-1] if heights else None)
        elif text == "; SKIPPABLE_END":
            self.scripts.end(line, len(heights))

    def command(self, opcode, args, command, line, section):
        if self.sequences:
            self.sequences.observe(opcode, args, line, section)
        self.heaters.observe(opcode, args, line, section, self.xy.active)
        self.scripts.observe(opcode, args, line, section)
        self.material.observe(opcode, args, line, section, self.xy.script)
        # Keep the original all-command digest authoritative, including ordering.
        self.streams.get(opcode, self.streams["other"]).update(command)
        if self.xy.script and opcode in ("M622", "M623"):
            self.xy.branch(opcode, line, section)
        if opcode == "M73":
            self.progress.observe(args, line, section)
        elif opcode.startswith("M73") and opcode != "M73.2":
            self.issues.setdefault("M73_syntax", dict(line=line, section=section))
        elif opcode.startswith("M20"):
            self.observe(opcode, args, line, section)
        elif opcode.startswith("G"):
            if section and opcode in ("G28", "G29"):
                self.issues.setdefault("unexpected_calibration", dict(line=line, section=section))
            elif opcode == "G29":
                if self.leveling is not None or not level_area(" ".join([opcode, *args])):
                    self.issues.setdefault("level_area", dict(line=line, section=section))
                else:
                    self.leveling = dict(zip(("x", "y", "width", "depth"), (float(v[1:]) for v in args[1:])))
            if opcode in ("G0", "G1", "G2", "G3", "G00", "G01", "G02", "G03"):
                self.progress.moves += 1
            if not self.started and opcode in ("G0", "G1", "G2", "G3", "G00", "G01", "G02", "G03", "G28"):
                self.started = True
                missing = [code + "_" + axis for code, axes in LIMITS.items()
                           for axis in axes if axis != "S" and (code, axis) not in self.initial]
                if missing:
                    self.issues["late_machine_limits"] = dict(line=line, section=section, missing=missing)
            self.xy.observe(opcode, args, line, section)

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
            if not self.started and math.isfinite(value):
                self.initial[opcode, axis] = value
            limit = LIMITS[opcode][axis]
            if opcode == "M204" and axis == "S":
                # Legacy Marlin shares S between print and travel.
                limit = min(limit, LIMITS[opcode]["T"])
            if math.isfinite(value) and value > self.peaks.get((opcode, axis), (0,))[0]:
                self.peaks[opcode, axis] = value, line, section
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
                declared = float(value) if re.fullmatch(r"[0-9]+(?:[.][0-9]+)?", value) else None
                if declared is not None and not math.isfinite(declared):
                    declared = None
                self.declared[code, axis] = declared
                initial = self.initial.get((code, axis))
                if initial is not None and declared is not None and initial != declared:
                    self.issues["initial_" + code + "_" + axis] = dict(declared=declared, emitted=initial)
                if declared != ceiling:
                    self.issues[key] = dict(expected=ceiling)
                    if declared and declared < ceiling:
                        # The desktop CLI may reduce the A1 limits on printer changes.
                        for parameter in ([axis, "S"] if code == "M204" and axis in "PT" else [axis]):
                            peak = self.peaks.get((code, parameter))
                            if peak and peak[0] > declared:
                                self.issues.setdefault("declared_" + code + "_" + parameter, dict(
                                    requested=peak[0], line=peak[1], section=peak[2], limit=declared))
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


    def acceleration_report(self):
        """Describe numeric evidence only. A matching signature cannot prove the writer."""
        axes = {"x": ("M201", "X"), "y": ("M201", "Y"), "travel": ("M204", "T")}
        declared = {name: self.declared.get(key) for name, key in axes.items()}
        catalog = {name: LIMITS[code][axis] for name, (code, axis) in axes.items()}
        signature = ("catalog" if declared == catalog else
                     "cli_reduction" if declared == CLI_REDUCTIONS else "other")
        return dict(signature=signature, declared=declared,
                    initial={name: self.initial.get(key) for name, key in axes.items()},
                    peak_shared_s=self.peaks.get(("M204", "S"), (None,))[0])


class OutsideArea(Exception):
    pass


class ObjectXY:
    """Track centerlines within OrcaSlicer object comments, in millimeters."""

    def __init__(self, issues):
        self.issues = issues
        self.active = self.script = False
        self.absolute = True
        self.mm = self.xy_plane = self.incremental_center = True
        self.pos = (None, None)
        self.moves = self.arcs = self.blocks = 0
        self.script_kind = None
        self.conditional_paths = {}
        self.branches = []
        self.entry = None

    def state(self):
        return self.pos, (self.absolute, self.mm, self.xy_plane, self.incremental_center)

    def merge(self, skipped, number, section):
        # The printer may skip the block. After the join only coordinates
        # common to both paths can anchor a relative move or an arc.
        position, modes = skipped
        current = self.state()[1]
        if modes != current:
            # A complete XY move cannot resolve a disputed unit, axis or arc
            # mode. Only an unconditional modal command can select it again.
            self.absolute, self.mm, self.xy_plane, self.incremental_center = (
                a if a == b else None for a, b in zip(modes, current))
            self.issues.setdefault("script_coordinate_mode", dict(line=number, section=section))
            self.pos = (None, None)
        else:
            self.pos = tuple(a if a == b else None for a, b in zip(position, self.pos))

    def branch(self, op, number, section):
        if op == "M622":
            if len(self.branches) < 16:
                self.branches.append(self.state())
                return
        elif self.branches:
            self.merge(self.branches.pop(), number, section)
            return
        self.record("branch_structure", number, section)
        self.pos = (None, None)

    def marker(self, line, number, section):
        if line in ("; SKIPPABLE_START", "; SKIPPABLE_END"):
            entering = line == "; SKIPPABLE_START"
            if self.script == entering:
                self.issues.setdefault("script_markers", dict(line=number, section=section))
            if entering:
                self.entry = self.state()
            elif self.entry is not None:
                if self.branches:
                    self.record("branch_structure", number, section)
                    self.pos = (None, None)
                self.merge(self.entry, number, section)
                self.entry = None
            self.branches.clear()
            self.script = entering
            self.script_kind = "other" if entering else None
            return
        if self.script and line.startswith("; SKIPTYPE:"):
            # Preserve both A1 park and probe locations without trusting the
            # comment as evidence that the firmware executed either branch.
            self.script_kind = {"; SKIPTYPE: timelapse": "timelapse",
                                "; SKIPTYPE: head_wrap_detect": "head_wrap_detect"}.get(line, "other")
            return
        start = line.startswith("; printing object ")
        if not start and not line.startswith("; stop printing object "):
            return
        if start == self.active:
            self.issues.setdefault("object_markers", dict(line=number, section=section))
        self.active = start
        self.blocks += int(start)

    def observe(self, op, args, number, section):
        if op in ("G90", "G91"):
            self.absolute = op == "G90"
            return
        if op in ("G90.1", "G91.1"):
            self.incremental_center = op == "G91.1"
            return
        if op in ("G17", "G18", "G19"):
            self.xy_plane = op == "G17"
            return
        if op in ("G20", "G21"):
            self.mm = op == "G21"
            return
        if not section or op in ("G28", "G29"):
            self.pos = (None, None)
            if self.active:
                self.record("xy_unknown", number, section)
            return
        try:
            self.move(op, args)
        except (ValueError, OverflowError):
            self.pos = (None, None)
            if self.active:
                self.record("xy_unknown", number, section)
        except OutsideArea:
            self.record("xy_outside", number, section)

    def record(self, issue, number, section):
        if self.script:
            if issue in ("xy_unknown", "xy_outside"):
                locations = self.conditional_paths.setdefault(self.script_kind, {})
                locations.setdefault(issue, dict(line=number, section=section))
            issue = "script_" + issue
        self.issues.setdefault(issue, dict(line=number, section=section))

    def move(self, op, args):
        if op not in ("G0", "G1", "G2", "G3", "G92") or not self.mm:
            raise ValueError
        values = {}
        for arg in args:
            key = arg[0].upper()
            if key in values or not re.fullmatch(r"[XYZEFIJP][-+]?(?:[0-9]+(?:[.][0-9]*)?|[.][0-9]+)", arg.upper()):
                raise ValueError
            values[key] = float(arg[1:])
            if not math.isfinite(values[key]):
                raise ValueError
        if op == "G92":
            if "X" in values or "Y" in values or not values:
                raise ValueError
            return
        arc = op in ("G2", "G3")
        if not arc and not ("X" in values or "Y" in values):
            return
        if self.absolute is None:
            raise ValueError
        start = self.pos
        end = []
        for axis, old in zip("XY", start):
            value = values.get(axis, old)
            if not self.absolute and axis in values:
                value = None if old is None else old + value
            end.append(value)
        self.pos = tuple(end)
        if not self.active:
            return
        if None in end or (None in start and (arc or "E" in values)):
            # An unknown X does not excuse a known out-of-bounds Y, or vice versa.
            if any(value is not None and not 0 <= value <= 256 for value in end):
                raise OutsideArea
            raise ValueError
        self.moves += 1
        self.point(*end)
        if None not in start:
            self.point(*start)
        if not arc:
            return
        if not self.xy_plane or not self.incremental_center or values.get("P", 1) != 1:
            raise ValueError
        self.arcs += 1
        cx = start[0] + values.get("I", 0)
        cy = start[1] + values.get("J", 0)
        r = math.hypot(start[0] - cx, start[1] - cy)
        other = math.hypot(end[0] - cx, end[1] - cy)
        if not math.isfinite(r) or not r or abs(r - other) > 0.01:
            raise ValueError
        angle = math.atan2(start[1] - cy, start[0] - cx)
        direction = 1 if op == "G3" else -1
        sweep = direction * (math.atan2(end[1] - cy, end[0] - cx) - angle) % math.tau
        if self.pos == start:
            sweep = math.tau
        elif not sweep:
            raise ValueError
        # The extrema of a circular sweep can only occur at its ends or cardinal angles.
        radius = max(r, other)
        for index, (dx, dy) in enumerate(((1, 0), (0, 1), (-1, 0), (0, -1))):
            if direction * (index * math.pi / 2 - angle) % math.tau <= sweep:
                self.point(cx + dx * radius, cy + dy * radius)

    @staticmethod
    def point(x, y):
        if not (0 <= x <= 256 and 0 <= y <= 256):
            raise OutsideArea

    def summary(self):
        if self.script:
            self.issues.setdefault("script_markers", {})
        if self.active or not self.blocks or not self.moves:
            self.issues.setdefault("object_markers", {})
        return dict(blocks=self.blocks, moves=self.moves, arcs=self.arcs, conditional_paths=self.conditional_paths)
