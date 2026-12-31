"""Replay the captured desktop motion reference without authorizing an export."""

import argparse
import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from check_exports import inspect_input, snapshot
from inputs import digest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model")
    parser.add_argument("--mac", action="store_true", help="Use the independent arm64 Mac 2.5.4 CLI capture")
    parser.add_argument("stl", type=Path)
    parser.add_argument("host", type=Path)
    parser.add_argument("--plate", type=int, help="One-based plate in a sliced 3MF")
    parser.add_argument("--aligned-cube", action="store_true",
                        help="Also require the 6000 mm/s² diagnostic Cube settings and complete command digest")
    parser.add_argument("--pyramid-profile", choices=("stock", "xy-control"),
                        help="Check the patched host Pyramid with stock or diagnostic X/Y limits")
    args = parser.parse_args()
    if args.mac and (args.aligned_cube or args.pyramid_profile):
        parser.error("The alignment controls were captured on Linux only")
    reference = Path(__file__).with_name("a1-mac-2.5.4.json" if args.mac else "a1-desktop-2.5.4.json")
    cases = json.loads(reference.read_text())["cases"]
    if args.model not in cases:
        parser.error("Expected one of " + ", ".join(cases))
    if args.pyramid_profile and args.model != "Pyramid":
        parser.error("The X/Y comparison requires the Pyramid fixture")
    if args.aligned_cube and args.model != "Cube":
        parser.error("The aligned control is only available for Cube")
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
    if "heights_sha256" in expected and row["heights_sha256"] != expected["heights_sha256"]:
        differences.append("layer heights")
    if info["streams"]["other"].hex() != expected["other_commands_sha256"]:
        differences.append("commands excluding M73/M201/M204")
    if args.pyramid_profile:
        # 2026-12-30. Only the X/Y machine limits changed in the host control.
        # The control matches desktop M73 and M201 but retains the A1 M204 guard.
        control = args.pyramid_profile == "xy-control"
        xy = "6000,6000" if control else "12000,12000"
        settings = {"machine_max_acceleration_x": xy, "machine_max_acceleration_y": xy,
                    "machine_max_acceleration_travel": "9000,9000",
                    "machine_max_acceleration_extruding": "12000,12000",
                    "travel_acceleration": "10000"}
        differences.extend(key for key, value in settings.items() if info["settings"].get(key) != value)
        streams = {
            "M73": ("7d1eeb20e91ecc1572ded78b30672eedee5d8aab07b608cedf84039edacd5863" if control else
                    "376e595ee2f5a2502f583afa361fd6d6beff487ade84a764608ae5ca75b239d2"),
            "M201": ("a479e6124c3cc5010e5a1b691a1aa7595774f950617aa72fecdaee28ac540cb6" if control else
                     "8dd94e8b4ec5337eefde76ec6be5e275bcd2d2fd95f598d969f51dca6671327c"),
            "M204": "ddf488fe0f284ae3f82cd2bd9dca4be8d8087f260ce56e5e9c083468b285405d",
        }
        differences.extend(key for key, value in streams.items() if info["streams"][key].hex() != value)
        if row["heights_sha256"] != "bf66977d777f5508c01e58fd06c1d3c42923b2f3fd17ddbb514292bc883a3ad8":
            differences.append("heights")
    if args.aligned_cube:
        # Official Linux 2.5.4 CLI control recorded in HOST_RESULTS.md.
        settings = {"machine_max_acceleration_" + axis: "6000,6000"
                    for axis in ("x", "y", "extruding", "travel")}
        settings["travel_acceleration"] = "6000"
        differences.extend(key for key, value in settings.items() if info["settings"].get(key) != value)
        if row["heights_sha256"] != "ffb5f585881c5f59fb931e36ca6d94a301e2d82d69322e9b7bd13efadd8c0ce2":
            differences.append("heights")
        if row["commands_sha256"] != "3c2abcfd5534a57404f232a57ee4d5f2cce87af02263bd7c3bd48b8fda01c4e4":
            differences.append("complete commands")
    print(json.dumps(dict(model=args.model, differences=differences,
                          thermal_review=row["thermal_review"], limit_issues=info["limit_issues"],
                          scope="Regression only. Export and printer limits still require review.")))
    return int(bool(differences))


if __name__ == "__main__":
    sys.exit(main())
