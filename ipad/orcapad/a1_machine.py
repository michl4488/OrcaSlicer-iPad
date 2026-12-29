# SPDX-License-Identifier: AGPL-3.0-only
"""Read-only checks for OrcaSlicer 2.5.4, A1 0.4 mm, PLA Basic and Textured PEI."""
import math
import re


class A1Heaters:
    """Track unconditional targets separately from possible firmware branches."""

    def __init__(self, issues):
        self.issues = issues
        self.depth = 0
        self.peak = 0.0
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
