# SPDX-License-Identifier: AGPL-3.0-only
"""Prepare the four desktop inputs or exercise the cached Linux package test."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from benchmark import RESOURCES
from inputs import a1_inputs, digest, fixtures

REFERENCE = json.loads(Path(__file__).with_name("a1-desktop-2.5.4.json").read_text())


def prepare(root):
    root.mkdir(exist_ok=False)
    for model in fixtures(root):
        if model.parent != root:
            shutil.copyfile(model, root / model.name)
    for name, case in REFERENCE["cases"].items():
        if digest(root / (name + ".stl")) != case["stl_sha256"]:
            raise ValueError(f"{name} differs from the recorded desktop fixture")
    # Keep expanded CLI settings separate from the GUI's stock profiles.
    for name, profile in a1_inputs(RESOURCES / "profiles").items():
        path = root / (name + ".json")
        path.write_text(json.dumps(profile | {"from": "User"}, sort_keys=True) + "\n", encoding="utf-8")
        if digest(path) != REFERENCE["profiles_sha256"][name]:
            raise ValueError(f"Different {name} profile")
    print("Four STL and three expanded CLI profile hashes verified.")


def exercise(root, binary, selected=None):
    from check_exports import inspect_input
    machine = a1_inputs(RESOURCES / "profiles")["machine"]
    for name, case in REFERENCE["cases"].items():
        if selected and name != selected:
            continue
        folder = root / name
        system = folder / "data/system"
        system.mkdir(parents=True)
        (folder / "data/user/default").mkdir(parents=True)
        for entry in (RESOURCES / "profiles").iterdir():
            if entry.is_dir() or entry.suffix == ".json":
                (system / entry.name).symlink_to(entry)
        with (folder / "host.log").open("w") as log:
            result = subprocess.run([binary, RESOURCES, folder / "data", folder,
                                     root / (name + ".stl"), "--reference"],
                                    cwd=folder, stdout=log, stderr=subprocess.STDOUT, timeout=60)
        warnings = [line.split()[-1] for line in (folder / "host.log").read_text().splitlines()
                    if line.startswith("Reference warning ")]
        expected_pair = ["10018003", "1000C003"] if name == "Pyramid" else []
        archive = folder / "reviewed.gcode.3mf"
        raw = folder / "reviewed.gcode"
        if (result.returncode != 0 or not archive.is_file() or
                sorted(warnings) != sorted(case["host_warnings"])):
            raise ValueError(f"{name} result or warnings differ. Inspect {folder / 'host.log'}")
        info = {}
        row = inspect_input(archive, None, info, machine)
        acc = info["acceleration_mm_s2"]
        if (row["motion_sha256"] != case["desktop"]["motion_sha256"] or
                info["streams"]["other"].hex() != case["desktop"]["other_commands_sha256"] or
                (row["layers"], row["filament_mm"]) != (case["layers"], case["filament_mm"]) or
                acc["signature"] != "catalog" or acc["initial"] != {"x": 12000, "y": 12000, "travel": 9000} or
                acc["peak_shared_s"] != 9000 or info["progress"] != case["host"]["progress"] or
                (row["bed_peak_c"], row["vitrification_c"]) != (65, 45) or
                info["layer_scripts"]["template_matches"] != row["layers"] or
                info["machine_sequences"] != {"startup": True, "shutdown": True} or
                set(info["limit_issues"]) != {"conditional_firmware_review", "conditional_heater",
                                              "conditional_filament_review", "script_xy_outside", "script_xy_unknown"}):
            raise ValueError(f"{name} reference regression")
        # The desktop translates only the sliced Bambu report. Preserve the
        # actual Orca profile ID in the raw plate, even on an A1.
        if (info["settings"].get("filament_ids") != "OFoiVqVM" or
                info.get("plate_fields", {}).get("filament.tray_info_idx") != ["GFA00"]):
            raise ValueError(f"{name} A1 filament ID mismatch")
        if name == "Pyramid":
            # Original 2.5.4 CLI report, including the two trailing empty entries.
            fields = info["plate_fields"]
            if fields["layer_filaments"] != [("", "98 99"), ("0", "0 97")] or fields.get("weight") != "1.71":
                raise ValueError("Pyramid layer assignments or reported weight differ from DesktopPyramid.xml")
        if (not info["checksum_present"] or info.get("outside") is not False or
                info.get("warning_count") != len(case["host_warnings"]) or info.get("bed_warning_count") != 1 or
                info.get("timelapse_codes") != expected_pair or info["payload_sha256"] != digest(raw) or
                digest(raw) != digest(folder / "reviewed-readback/preview.gcode")):
            raise ValueError(f"{name} sliced plate or warning mismatch")
        print(name, row["layers"], info["progress"]["updates"], sorted(info["limit_issues"]), "read back", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="New directory for diagnostic files only")
    parser.add_argument("--host-test", type=Path, help="Trusted local link-host.sh --a1-package executable")
    parser.add_argument("--model", choices=REFERENCE["cases"], help="Limit the host run to one fixture")
    args = parser.parse_args()
    if args.model and not args.host_test:
        parser.error("--model requires --host-test")
    root = args.directory.absolute()
    prepare(root)
    if args.host_test:
        exercise(root, args.host_test.resolve(strict=True), args.model)
