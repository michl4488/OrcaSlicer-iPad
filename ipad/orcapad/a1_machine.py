# SPDX-License-Identifier: AGPL-3.0-only
"""Read-only checks for OrcaSlicer 2.5.4, A1 0.4 mm, PLA Basic and Textured PEI."""
import math
import re
import struct


class A1Heaters:
    """Track unconditional targets separately from possible firmware branches."""

    def __init__(self, issues):
        self.issues = issues
        self.depth = 0
        self.peak = 0.0
        self.bed_s = 0
        self.bed_r = None
        self.targets = {"bed": None, "nozzle": None}
        self.off = {}
        self.ready = None

    def observe(self, op, args, line, section, active):
        def flag(key):
            self.issues.setdefault(key, dict(line=line, section=section))

        if active and self.off:
            flag("object_after_shutdown")
        if section and self.ready is None:
            self.ready = self.targets.copy()
        if op == "M622":
            self.depth += 1
        elif op == "M623":
            if self.depth:
                self.depth -= 1
            else:
                flag("machine_guards")
        if not op.startswith(("M104", "M109", "M140", "M190")):
            return
        if op not in ("M104", "M109", "M140", "M190") or not args:
            flag("heater_syntax")
            return
        # The two A1 M109 H parameters are distinct from the S target.
        fields = [a.upper() for a in args]
        allowed_wait = op == "M109" and fields in (["S25", "H140"], ["S220", "H300"])
        if len(fields) != 1 and not allowed_wait:
            flag("heater_syntax")
            return
        if not re.fullmatch(r"[SR][+]?(?:[0-9]+(?:[.][0-9]*)?|[.][0-9]+)", fields[0]):
            flag("heater_syntax")
            return
        target = float(fields[0][1:])
        if not math.isfinite(target) or (fields[0][0] == "R" and op not in ("M109", "M190")):
            flag("heater_syntax")
            return
        heater = "nozzle" if op in ("M104", "M109") else "bed"
        if heater == "nozzle":
            self.peak = max(self.peak, target)
        elif fields[0][0] == "S":
            # 2.5.4 GCodeProcessor::process_M140/M190 reads a float S then casts
            # to int. R waits remain part of the independent thermal audit.
            if target > 2147483520:
                raise ValueError("Bed target outside the processor's integer range")
            self.bed_s = max(self.bed_s, int(struct.unpack("f", struct.pack("f", target))[0]))
        else:
            self.bed_r = max(self.bed_r or 0, target)
        if target > (220 if heater == "nozzle" else 65):
            flag(heater + "_target")
        if self.depth:
            flag("conditional_heater")
            return
        if section:
            if target:
                flag("heater_restart" if self.off else "layer_heater_change")
            elif active:
                flag("heater_off_in_object")
            else:
                self.off.setdefault(heater, section)
        self.targets[heater] = target

    def finish(self, layers):
        if self.depth:
            self.issues.setdefault("machine_guards", {})
        ready = self.ready or {}
        if ready.get("nozzle") != 220 or not ready.get("bed"):
            self.issues["heater_start"] = True
        stopped = {}
        for heater, target in self.targets.items():
            stopped[heater] = target == 0 and self.off.get(heater) == layers
            if not stopped[heater]:
                self.issues[heater + "_shutdown"] = True
        return dict(first_layer_targets_c=ready, nozzle_peak_c=self.peak, final_layer_off=stopped)


# Literal expansions from the verified 2.5.4 A1 Cube control. Only for the
# 0.20 mm Standard / 0.4 mm / PLA Basic fixture. Never evaluate expressions
# from a file being compared or substitute a changed preset's higher limits.
A1_VALUES = {
    "[bed_temperature_initial_layer_single]": "65",
    "[initial_no_support_extruder]": "0",
    "[nozzle_diameter]": "0.4",
    "[nozzle_temperature_initial_layer]": "220",
    "{filament_type[initial_no_support_extruder]}": "PLA",
    "{nozzle_temperature_initial_layer[initial_extruder]}": "220",
    "{nozzle_temperature_initial_layer[initial_no_support_extruder]}": "220",
    "{nozzle_temperature[initial_extruder]}": "220",
    "{nozzle_temperature_initial_layer[initial_extruder]-50}": "170",
    "{flush_volumetric_speeds[initial_no_support_extruder]/2.4053*60}": "523.843",
    "{outer_wall_volumetric_speed/2.4*60}": "377.08",
    "{outer_wall_volumetric_speed/2.4}": "6.28466",
    "{outer_wall_volumetric_speed/(24/20) * 60}": "904.991",
    "{outer_wall_volumetric_speed/(0.3*0.5)/4 * 60}": "1508.32",
    "{outer_wall_volumetric_speed/(0.3*0.5) * 60}": "6033.27",
    "{-0.02}": "-0.02",
}
LEVEL_AREA = "G29 A1 X{first_layer_print_min[0]} Y{first_layer_print_min[1]} I{first_layer_print_size[0]} J{first_layer_print_size[1]}"


def machine_commands(template, height, center):
    """Select the pinned PLA, Textured PEI, by-layer branches only."""
    conditions = {
        '{if (filament_type[initial_no_support_extruder] == "PLA") && (nozzle_diameter != 0.2)}': True,
        '{if curr_bed_type=="Textured PEI Plate"}': True,
        '{if !spiral_mode && print_sequence != "by object"}': True,
        '{if (max_layer_z + 100.0) < 256}': height + 100 < 256,
    }
    values = dict(A1_VALUES)
    values.update({"{max_layer_z + 0.4}": f"{height + 0.4:g}",
                   "{max_layer_z + 100.0}": f"{height + 100:g}",
                   "{max_layer_z +98.0}": f"{height + 98:g}",
                   "{first_layer_center_no_wipe_tower[1]}": f"{center:g}"})
    keys = sorted(values, key=len, reverse=True)
    commands = []
    branch = None
    for raw in template.splitlines():
        code = " ".join(raw.partition(";")[0].split())
        if not code:
            continue
        if code in conditions and branch is None:
            branch = conditions[code]
        elif code == "{else}" and branch is not None:
            branch = not branch
        elif code == "{endif}" and branch is not None:
            branch = None
        elif code.startswith("{"):
            return None
        elif branch is not False:
            if code == LEVEL_AREA:
                commands.append(code)
                continue
            if "{" in code or "[" in code:
                for key in keys:
                    code = code.replace(key, values[key])
                if "{" in code or "[" in code:
                    return None
            commands.append(code)
    return commands if commands and branch is None else None


def level_area(code):
    match = re.fullmatch(r"G29 A1 X([0-9.]+) Y([0-9.]+) I([0-9.]+) J([0-9.]+)", code)
    if not match:
        return False
    try:
        x, y, width, depth = map(float, match.groups())
    except ValueError:
        return False
    return width > 0 and depth > 0 and x + width <= 256 and y + depth <= 256


class A1Sequences:
    """Bounded comparison of startup and shutdown against the local system catalog."""

    def __init__(self, issues, machine):
        self.issues = issues
        self.machine = machine
        self.start = []
        self.end = []
        self.last = None
        self.end_section = None

    def observe(self, op, args, line, section):
        if op == "M73" and {a[0].upper() for a in args} == {"P", "R"}:
            return  # Timed updates have their own checks and full command digest.
        if section and self.end_section is None:
            if op != "M981" or args != ["S0", "P20000"]:
                self.last = (line, "M106 S0" if op == "M106" and args == ["S0"] else "")
                return
            self.end_section = section
            if self.last:
                self.end.append(self.last)
        block = self.end if section else self.start
        if len(block) >= 1024 or len(args) > 64 or sum(map(len, args)) + len(op) > 512:
            self.issues.setdefault("machine_sequence_size", dict(line=line, section=section))
            return
        block.append((line, " ".join((op, *args))))

    def compare(self, name, actual, expected):
        for i in range(max(len(actual), len(expected))):
            if i < len(actual) and i < len(expected):
                line, code = actual[i]
                target = expected[i]
                if (level_area(code) if target == LEVEL_AREA else code == target):
                    continue
            self.issues[name + "_sequence"] = dict(
                command=i + 1, line=actual[i][0] if i < len(actual) else None)
            return False
        return True

    def finish(self, heights, center, settings):
        reference = dict(filament_type="PLA", nozzle_temperature="220", nozzle_temperature_initial_layer="220",
                         textured_plate_temp="65", textured_plate_temp_initial_layer="65")
        for key, value in reference.items():
            if settings.get(key) != value:
                self.issues[key] = dict(expected=value)
        height = max(heights)
        start = machine_commands(self.machine["machine_start_gcode"], height, 0)
        end = machine_commands(self.machine["machine_end_gcode"], height, center or 0)
        if not start or not end:
            self.issues["unsupported_machine_template"] = True
            return dict(startup=False, shutdown=False)
        # M201, M203 and M204 vary between the desktop CLI and bridge and
        # are checked by A1Limits. Check order here, including the jerk line.
        header = [code.split()[0] for _, code in self.start[:3]]
        if header != ["M201", "M203", "M204"]:
            self.issues["machine_header"] = True
        start = ["M205 X9.00 Y9.00 Z3.00 E3.00"] + start
        start += ["M106 P3 S200", "G90", "G21", "M83", "M981 S1 P20000", "M106 S0"]
        end = ["M106 S0", "M981 S0 P20000"] + end
        if self.end_section != len(heights) or height + 0.4 > 256 or center is None:
            self.issues["shutdown_position"] = True
        startup = self.compare("startup", self.start[3:], start)
        shutdown = self.compare("shutdown", self.end, end)
        complete = "machine_sequence_size" not in self.issues
        return dict(startup=complete and startup and "machine_header" not in self.issues,
                    shutdown=complete and shutdown and "shutdown_position" not in self.issues)
