# SPDX-License-Identifier: AGPL-3.0-only
"""Streaming checks for single-filament A1 0.4 mm and PLA Basic exports."""
import math
import re


# Pinned BBL machine, filament and process. Never expand limits from file settings.
REFERENCE = dict(use_relative_e_distances="1", use_firmware_retraction="0",
                 retraction_length="0.8", retract_restart_extra="0",
                 retraction_speed="30", deretraction_speed="30",
                 close_fan_the_first_x_layers="1", filament_diameter="1.75")
NUMBER = re.compile(r"[-+]?(?:[0-9]+(?:[.][0-9]*)?|[.][0-9]+)")


class A1Material:
    def __init__(self, issues):
        self.issues = issues
        self.relative = False
        self.start_depth = 0
        self.conditional_mm = 0.0
        self.feed = None
        self.fan = None
        self.peak_fan = self.fan_changes = 0
        self.layer_mm = self.start_mm = self.pending = self.longest = 0.0
        self.paths = self.starts = self.retracts = self.restores = self.parts = 0

    def observe(self, op, args, line, section, script):
        def flag(key):
            self.issues.setdefault(key, dict(line=line, section=section))

        if not section and op in ("M622", "M623"):
            if op == "M622":
                self.start_depth += 1
            elif self.start_depth:
                self.start_depth -= 1
            else:
                flag("startup_guards")
            return
        if op.startswith(("M106", "M107")):
            fields = {}
            for arg in args:
                key = arg[0].upper()
                if not re.fullmatch(r"[PSps][0-9]{1,3}", arg) or key in fields:
                    flag("fan_syntax")
                    return
                fields[key] = int(arg[1:])
            if op not in ("M106", "M107") or ("S" in fields) != (op == "M106"):
                flag("fan_syntax")
                return
            channel, pwm = fields.get("P", 1), fields.get("S", 0)
            if channel not in (1, 2, 3) or pwm > 255:
                flag("fan_range")
                return
            if channel == 1:
                if script:
                    flag("conditional_fan")
                    return
                self.fan = None if self.start_depth else pwm
                self.fan_changes += 1
            return
        if op in ("M82", "M83"):
            if not script:
                self.relative = op == "M83" and not args and not self.start_depth
            if section and (op == "M82" or args):
                flag("extrusion_mode")
            return
        if section and op == "G20":
            flag("extrusion_units")
        if section and op in ("G10", "G11"):
            flag("firmware_retraction")
        if op not in ("G0", "G1", "G2", "G3"):
            return
        values = {}
        for arg in args:
            key = arg[0].upper()
            if key not in ("E", "F"):
                continue
            if key in values or not NUMBER.fullmatch(arg[1:]) or not math.isfinite(float(arg[1:])):
                flag("extrusion_syntax")
                self.feed = None
                return
            values[key] = float(arg[1:])
        if "F" in values:
            self.feed = None if script or self.start_depth else values["F"]
        if "E" not in values:
            return
        e = values["E"]
        moving = any(arg[0].upper() in ("X", "Y") for arg in args)
        if not section:
            # Include XY calibration lines, never stationary purge commands.
            if moving and e > 0:
                if self.start_depth:
                    self.conditional_mm += e
                else:
                    self.start_mm += e
                self.starts += 1
            return
        if not self.relative or script:
            flag("extrusion_mode")
            return
        if not e:
            return
        if not moving and (self.feed is None or not 0 < self.feed <= 1800):
            flag("stationary_e_feed")
        # A retraction can span a stationary move and several XY wipe segments.
        # The writer rounds each E value to five decimal places.
        if e < 0:
            if not self.parts:
                self.retracts += 1
            self.parts += 1
            self.pending -= e
            self.longest = max(self.longest, self.pending)
            if self.pending > 0.8 + self.parts * 0.000005 + 1e-9:
                flag("retraction_length")
        elif not moving:
            if not self.parts or abs(e - self.pending) > (self.parts + 1) * 0.000005 + 1e-9:
                flag("retraction_restore")
            self.restores += 1
            self.pending = self.parts = 0
        else:
            if self.parts:
                flag("retraction_unrestored")
            if self.fan is None or (section == 1 and self.fan != 0):
                flag("deposition_fan")
            self.peak_fan = max(self.peak_fan, self.fan or 0)
            self.paths += 1
            self.layer_mm += e

    def finish(self, settings, filament):
        for key, expected in REFERENCE.items():
            if settings.get(key) != expected:
                self.issues.setdefault(key, dict(expected=expected))
        if self.start_depth:
            self.issues["startup_guards"] = True
        if self.conditional_mm:
            self.issues["conditional_filament_review"] = True
        if self.fan != 0:
            self.issues["fan_shutdown"] = True
        if not self.paths:
            self.issues["missing_deposition"] = True
        # The reference footer is rounded to two decimals. Do not equate
        # conditional start moves with physically consumed filament.
        total = self.layer_mm + self.start_mm + self.conditional_mm
        if not math.isfinite(total) or not math.isfinite(self.longest):
            raise ValueError("Invalid extrusion sum")
        if abs(total - filament) > 0.005 + (self.paths + self.starts) * 0.000005 + 1e-9:
            self.issues["filament_total"] = True
        return dict(layer_xy_mm=round(self.layer_mm, 5), startup_xy_mm=round(self.start_mm, 5),
                    conditional_startup_xy_mm=round(self.conditional_mm, 5),
                    retractions=self.retracts, restores=self.restores, max_retraction_mm=round(self.longest, 5),
                    final_retraction_mm=round(self.pending, 5), part_fan_commands=self.fan_changes,
                    peak_deposition_pwm=self.peak_fan, final_part_pwm=self.fan)
