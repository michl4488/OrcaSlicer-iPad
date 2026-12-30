# SPDX-License-Identifier: AGPL-3.0-only
"""Stage the pinned desktop Bambu filament ID lookup without a printer agent."""
import json
from pathlib import Path
import re
import sys

# OrcaSlicer 74449c73, src/slic3r/Utils/BBLPrinterAgent.cpp:58,231.
# Only the plate report uses the Bambu ID. Keep Orca IDs in project profiles.
CATALOG = Path(__file__).resolve().parent / "upstream/upstream/orcaslicer/resources/printers/bambu_filament_ids.json"


def generate():
    doc = json.loads(CATALOG.read_text(encoding="utf-8"))
    rows = []
    for orca, entry in sorted(doc["filaments"].items()):
        bambu = entry["bambu_id"]
        if not all(re.fullmatch(r"[a-zA-Z0-9]+", value) for value in (orca, bambu)):
            raise ValueError("Unexpected filament ID in pinned catalog")
        rows.append(f'        {{"{orca}", "{bambu}"}},')
    if not rows:
        raise ValueError("Missing Bambu filament IDs")
    return """// SPDX-License-Identifier: AGPL-3.0-only
// Generated from OrcaSlicer's resources/printers/bambu_filament_ids.json.
// Adapted from BBLPrinterAgent::bambu_filament_id (OrcaSlicer 74449c73).
#pragma once
#include <string>
#include <unordered_map>

static inline void ipad_orca_plate_filament_id(std::string &id, bool bambu)
{
    if (!bambu) return;
    static const std::unordered_map<std::string, std::string> ids = {
""" + "\n".join(rows) + """
    };
    const auto it = ids.find(id);
    if (it != ids.end()) id = it->second;
}
"""


if __name__ == "__main__":
    with Path(sys.argv[1]).open("x", encoding="utf-8") as out:
        out.write(generate())
