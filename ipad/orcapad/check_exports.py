# SPDX-License-Identifier: AGPL-3.0-only
"""Compare existing A1 files only. No slicer, printer, network or output file."""
import argparse
import json
from pathlib import Path
import sys

from benchmark import inspect_gcode


def snapshot(path):
    if path.is_symlink() or not path.is_file():
        raise ValueError("Expected a regular file")
    stat = path.stat()
    return stat.st_dev, stat.st_ino, stat.st_size, stat.st_mtime_ns


def compare_exports(ipad, desktop):
    files = (ipad, desktop)
    before = [snapshot(path) for path in files]
    if before[0][:2] == before[1][:2]:
        raise ValueError("Choose distinct iPad and desktop files")
    details = [{}, {}]
    rows = [inspect_gcode(path, audit=info) for path, info in zip(files, details)]
    if before != [snapshot(path) for path in files]:
        raise ValueError("An input changed during comparison")
    left, right = rows
    fields = {
        "layer_count": "layers", "layer_heights": "heights_sha256", "material": "filament_mm",
        "motions": "motion_sha256", "commands": "commands_sha256", "settings": "settings_sha256",
        "bed_peak": "bed_peak_c", "vitrification": "vitrification_c",
    }
    differences = [name for name, key in fields.items() if left[key] != right[key]]
    a, b = [info["settings"] for info in details]
    # Do not publish machine templates, paths or values from user profiles.
    changed = sorted(key for key in a.keys() | b.keys() if a.get(key) != b.get(key))
    heights, reference = [info["heights"] for info in details]
    first = next((index for index, pair in enumerate(zip(heights, reference), 1)
                  if pair[0] != pair[1]), None)
    if first is None and len(heights) != len(reference):
        first = min(len(heights), len(reference)) + 1
    review = {}
    for platform, row, detail in zip(("ipad", "desktop"), rows, details):
        review[platform] = {key: row[key] for key in (
            "layers", "filament_mm", "bed_peak_c", "vitrification_c", "thermal_review")}
        review[platform]["warning_marker"] = detail.get("warning_marker", False)
    flagged = any(row["thermal_review"] or row["warning_marker"] for row in review.values())
    return dict(comparison="review" if differences or flagged else "matched",
                differences=differences, first_different_layer=first, changed_keys=changed,
                inputs=review, printer_limits_verified=False)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ipad", required=True, type=Path)
    parser.add_argument("--desktop", required=True, type=Path)
    args = parser.parse_args(argv)
    try:
        result = compare_exports(args.ipad, args.desktop)
    except (OSError, ValueError, OverflowError):
        print("Cannot compare. Check for distinct, complete OrcaSlicer 2.5.4 A1 reference files, "
              "matching required profiles and valid temperature settings.", file=sys.stderr)
        return 2
    print(json.dumps(result, indent=2, allow_nan=False))
    return 0 if result["comparison"] == "matched" else 1


if __name__ == "__main__":
    sys.exit(main())
