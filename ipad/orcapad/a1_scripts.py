# SPDX-License-Identifier: AGPL-3.0-only
"""Compare A1 layer scripts with the local OrcaPad template. Never run profile code."""
from hashlib import sha256
import re


def expected_commands(template, section, mass_check):
    # Only the three fixed branches inside the pinned A1 SKIPPABLE block.
    # GCode.cpp sets in_head_wrap_detect_zone from the projected objects and hull.
    conditions = {"{if layer_num == 2}": section == 3,
                  "{if layer_num > 2}": section > 3,
                  "{if !in_head_wrap_detect_zone}": mass_check}
    _, start, rest = template.partition("; SKIPPABLE_START")
    body, end, _ = rest.partition("; SKIPPABLE_END")
    active = [True]
    commands = []
    for line in body.splitlines():
        code = line.partition(";")[0].strip()
        if code in conditions:
            active.append(active[-1] and conditions[code])
        elif code == "{endif}" and len(active) > 1:
            active.pop()
        elif code and active[-1]:
            code = code.replace("{max_layer_z + 0.4}", "@Z")
            code = code.replace("{first_layer_center_no_wipe_tower[1]}", "@Y")
            if "{" in code or "}" in code:
                return None
            commands.append(" ".join(code.split()))
    return tuple(commands) if start and end and len(active) == 1 and commands else None


class A1Scripts:
    """Bounded streaming audit of emitted commands, independent of embedded settings."""

    def __init__(self, issues, template):
        self.issues = issues
        self.patterns = {}
        if template is not None:
            for layer in (1, 3, 4):
                for mass in (True, False):
                    self.patterns[layer, mass] = expected_commands(template, layer, mass)
        self.stream = sha256()
        self.section = None
        self.mass = None
        self.center = None
        self.blocks = self.matched = self.parks = self.probes = self.g39 = self.g39_3 = 0

    def begin(self, line, section, height):
        if self.section is not None or section != self.blocks + 1:
            self.issues.setdefault("script_order", dict(line=line, section=section))
        self.section = section
        self.height = height
        self.blocks += 1
        self.index = 0
        layer = 1 if section < 3 else min(section, 4)
        self.options = {mass: pattern for (key, mass), pattern in self.patterns.items()
                        if key == layer and pattern and self.mass in (None, mass)}
        self.stream.update(f"layer {section}\n".encode())

    def observe(self, op, args, line, section):
        if self.section is None:
            if re.match(r"^G39(?:[.]3)?(?:$|[A-Z])", op):
                self.issues.setdefault("unmarked_probe", dict(line=line, section=section))
            return
        if op == "M73" and {arg[0].upper() for arg in args} == {"P", "R"}:
            return  # The independent progress audit checks interleaved updates.
        code = " ".join((op, *args))
        self.stream.update((code + "\n").encode())
        self.parks += code == "G1 X-48.2 F3000"
        self.probes += code == "G0 X261 Y250 F20000"
        self.g39 += op == "G39"
        self.g39_3 += op == "G39.3"
        if not self.patterns:
            return
        # The Y center is model-dependent. Check its range and consistency,
        # retaining the actual value in the inter-file command comparison.
        center = re.fullmatch(r"G1 X0 Y([0-9]+(?:[.][0-9]+)?) F18000", code)
        lift = re.fullmatch(r"(G[01]) Z([0-9]+(?:[.][0-9]+)?)( F4000)?", code)
        if "@" in code:
            self.options.clear()  # Never accept literal placeholders from a file.
        if center:
            value = float(center[1])
            if 0 <= value <= 256 and self.center in (None, value):
                self.center = value
                code = "G1 X0 Y@Y F18000"
        elif lift and self.height is not None and not (section == 3 and lift[1] == "G0"):
            if abs(float(lift[2]) - (self.height + 0.4)) < 1e-8:
                code = lift[1] + " Z@Z" + (lift[3] or "")
        self.options = {mass: seq for mass, seq in self.options.items()
                        if self.index < len(seq) and seq[self.index] == code}
        self.index += 1
        if not self.options:
            self.issues.setdefault("script_commands", dict(line=line, section=section))

    def end(self, line, section):
        if self.section is None or self.section != section:
            self.issues.setdefault("script_order", dict(line=line, section=section))
        elif self.patterns:
            choices = [mass for mass, seq in self.options.items() if self.index == len(seq)]
            if len(choices) == 1:
                self.mass = choices[0]
                self.matched += 1
            else:
                self.issues.setdefault("script_commands", dict(line=line, section=section))
        self.section = None

    def summary(self, settings, layers):
        if self.patterns and (settings.get("spiral_mode"), settings.get("print_sequence")) != ("0", "by layer"):
            self.issues["script_mode_unverified"] = True
        elif self.patterns:
            if self.blocks != layers or self.section is not None:
                self.issues["script_coverage"] = dict(expected=layers, found=self.blocks)
        if self.blocks:
            # Even exact matches include off-bed targets and firmware-only decisions.
            self.issues["conditional_firmware_review"] = True
        return dict(blocks=self.blocks, template_matches=self.matched if self.patterns else None,
                    mass_check_branch=self.mass, timelapse_parks=self.parks, probe_positions=self.probes,
                    g39=self.g39, g39_3=self.g39_3)
