# SPDX-License-Identifier: AGPL-3.0-only
"""Refresh the OrcaPad settings resources for the staged Desktop 2.5.5 sources."""
import json
from pathlib import Path
import re
import subprocess
import sys


def update_schema(options, source):
    # These are the three UI definition changes in PrintConfig.cpp since 2.5.4.
    index = {entry["key"]: entry for entry in options}
    for key in ("extruder_printable_height", "retraction_distances_when_cut", "belt_printer_infinite_y"):
        block = source.split(f'this->add("{key}",', 1)[1].split("def->set_default_value", 1)[0]
        if key == "belt_printer_infinite_y":
            text = block.split("def->tooltip = L(", 1)[1].split(");", 1)[0]
            index[key]["tooltip"] = "".join(json.loads(line.strip()) for line in text.splitlines())
        else:
            for field in ("min", "max"):
                value, = re.findall(rf"def->{field}\s*=\s*(\d+);", block)
                index[key][field] = float(value)


def main(stage):
    resources = stage / "Sources/OrcaPad/Resources"
    engine = stage / "upstream/orcaslicer"
    schema = resources / "config-schema.json"
    options = json.loads(schema.read_bytes())
    update_schema(options, (engine / "src/libslic3r/PrintConfig.cpp").read_text())
    schema.write_text(json.dumps(options, ensure_ascii=False, separators=(",", ":")) + "\n")

    # The upstream extractor has a fixed 2.4.2 label. Record the actual input.
    subprocess.run([sys.executable, "-B", stage / "Bridge/tools/extract_settings_layout.py"], check=True)
    layout = resources / "settings-layout.json"
    pages = json.loads(layout.read_bytes())
    pages["source"] = "OrcaSlicer v2.5.5 src/slic3r/GUI/Tab.cpp"
    layout.write_text(json.dumps(pages, indent=1) + "\n")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
