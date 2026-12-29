"""Replay the captured desktop motion reference without authorizing an export."""

import argparse
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from check_exports import inspect_input, snapshot
from inputs import digest


def main():
    reference = Path(__file__).with_name("a1-desktop-2.5.4.json")
    cases = json.loads(reference.read_text())["cases"]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", choices=cases)
    parser.add_argument("stl", type=Path)
    parser.add_argument("host", type=Path)
    parser.add_argument("--plate", type=int, help="One-based plate in a sliced 3MF")
    args = parser.parse_args()
    case = cases[args.model]
    before = snapshot(args.stl), snapshot(args.host)
    if digest(args.stl) != case["stl_sha256"]:
        parser.error("STL differs from the desktop fixture")
    info = {}
    row = inspect_input(args.host, args.plate, info)
    if before != (snapshot(args.stl), snapshot(args.host)):
        parser.error("Input changed during inspection")
    expected = case["desktop"]
    differences = [key for key in ("layers", "filament_mm") if row[key] != case[key]]
    if row["motion_sha256"] != expected["motion_sha256"]:
        differences.append("motion")
    if info["streams"]["other"].hex() != expected["other_commands_sha256"]:
        differences.append("commands excluding M73/M201/M204")
    print(json.dumps(dict(model=args.model, differences=differences,
                          thermal_review=row["thermal_review"], limit_issues=info["limit_issues"],
                          scope="Regression only. Export and printer limits still require review.")))
    return int(bool(differences))


if __name__ == "__main__":
    sys.exit(main())
