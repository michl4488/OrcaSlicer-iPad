# SPDX-License-Identifier: AGPL-3.0-only
"""Compare existing A1 files only. No slicer, printer, network or output file."""
import argparse
from hashlib import md5, sha256
import json
from pathlib import Path
import re
import sys
from xml.etree import ElementTree as ET
import zipfile
import zlib

from benchmark import RESOURCES, inspect_gcode
from inputs import TEMPLATES, a1_inputs, digest
from a1_limits import A1Limits


def snapshot(path):
    if path.is_symlink() or not path.is_file():
        raise ValueError("Expected a regular file")
    stat = path.stat()
    return stat.st_dev, stat.st_ino, stat.st_size, stat.st_mtime_ns


def plate_report(archive, index, info):
    name = "Metadata/slice_info.config"
    info["report"] = "unavailable"
    if name not in archive.namelist():
        return
    if archive.getinfo(name).file_size > 2 * 1024 * 1024:
        raise ValueError("Oversized plate report")
    xml = archive.read(name).decode("utf-8")
    if "\0" in xml or "<!DOCTYPE" in xml or "<!ENTITY" in xml:
        raise ValueError("Unsupported plate report")
    root = ET.fromstring(xml)
    if root.tag != "config":
        raise ValueError("Unknown plate report")
    # The 2.5.4 writer stores each warning directly on a single plate.
    # An unassigned warning cannot establish a clean plate, even when the
    # selected G-code matches a separate warning-free file.
    plates = root.findall("plate")
    if len(plates) != sum(1 for _ in root.iter("plate")):
        raise ValueError("Nested plate report")
    if sum(len(p.findall("warning")) for p in plates) != sum(1 for _ in root.iter("warning")):
        raise ValueError("Unassigned plate warning")
    info["report_plates"] = len(plates)
    seen = set()
    for plate in plates:
        warnings = plate.findall("warning")
        if len(warnings) > 256:
            raise ValueError("Too many plate warnings")
        numbers = plate.findall("metadata[@key='index']")
        if len(numbers) != 1 or not re.fullmatch(r"[1-9][0-9]{0,2}", numbers[0].get("value", "")):
            raise ValueError("Invalid plate metadata index")
        number = int(numbers[0].get("value"))
        if number in seen or number > 256:
            raise ValueError("Ambiguous plate report")
        seen.add(number)
        if number != index:
            continue
        outside = plate.findall("metadata[@key='outside']")
        bounds = outside[0].get("value") if len(outside) == 1 else None
        # Compare the selected report only. Keep arbitrary strings and profile
        # identifiers private, including warning text and tray IDs.
        fields = {}
        for key in ("outside", "printer_model_id", "nozzle_diameters", "timelapse_type",
                    "prediction", "first_layer_time", "weight", "support_used", "filament_maps"):
            items = plate.findall(f"metadata[@key='{key}']")
            if len(items) > 1:
                raise ValueError("Ambiguous plate field")
            if items:
                if "value" not in items[0].attrib:
                    raise ValueError("Missing plate field value")
                fields[key] = items[0].get("value")
        # The writer iterates an unordered map. Compare the assignments
        # independently of element order, keeping every inclusive range.
        lists = plate.findall("layer_filament_lists")
        if len(lists) > 1:
            raise ValueError("Ambiguous layer filament lists")
        assignments = plate.findall("layer_filament_lists/layer_filament_list")
        fields["layer_filaments"] = sorted((item.attrib["filament_list"], item.attrib["layer_ranges"])
                                           for item in assignments)
        fields["warnings"] = [(w.get("error_code"), w.get("level"), w.get("msg")) for w in warnings]
        filaments = plate.findall("filament")
        if len(filaments) > 256:
            raise ValueError("Too many filament records")
        for key in ("id", "type", "color", "tray_info_idx", "used_m", "used_g",
                    "nozzle_diameter", "used_for_object", "used_for_support"):
            fields["filament." + key] = [f.get(key) for f in filaments]
        info["plate_fields"] = fields
        # Return only the two known IDs. Preserve the count of all records.
        timelapse = [w.get("error_code") for w in warnings
                     if w.get("msg") == "not_support_traditional_timelapse"
                     and (w.get("error_code"), w.get("level")) in (("10018003", "2"), ("1000C003", "3"))]
        info["bed_warning_count"] = sum(
            w.get("msg") == "bed_temperature_too_high_than_filament" and
            w.get("level") == "3" and w.get("error_code") == "1000C001" for w in warnings)
        info.update(report="present", outside={"true": True, "false": False}.get(bounds),
                    warning_count=len(warnings), timelapse_codes=timelapse)
        if any(w.get("error_code", "").upper() == "1000C001" for w in warnings):
            info["warning_marker"] = True


def checked_lines(source, size, expected, info):
    payload = sha256()
    digest = md5(usedforsecurity=False) if expected is not None else None
    count = 0
    while raw := source.readline(1048577):
        payload.update(raw)
        count += len(raw)
        if len(raw) > 1048576 or count > size:
            raise ValueError("Oversized G-code line or stream")
        if digest:
            digest.update(raw)
        yield raw.decode("utf-8")
    if count != size or (digest and digest.hexdigest() != expected):
        raise ValueError("Incomplete G-code or invalid plate checksum")
    info["payload_sha256"] = payload.hexdigest()


def inspect_input(path, index, info, machine=None, version="2.5.5"):
    limits = A1Limits(machine)
    row = read_plate(path, index, info, limits, version)
    row["version"] = version
    info["progress"] = limits.progress.finish(info["settings"], row["layers"])
    info["progress_trace"] = limits.progress
    info["streams"] = {name: stream.digest() for name, stream in limits.streams.items()}
    info["layer_scripts"] = limits.scripts.summary(info["settings"], row["layers"])
    info["script_digest"] = limits.scripts.stream.digest()
    if limits.sequences:
        info["machine_sequences"] = limits.sequences.finish(info["heights"], limits.scripts.center, info["settings"])
    info["heater_audit"] = limits.heaters.finish(row["layers"])
    # Single used filament in the A1 reference. Never use this prediction
    # to clear the conservative bed review or ignore an actual warning.
    info["bed_warning"] = dict(peak_s_c=limits.heaters.bed_s, peak_r_c=limits.heaters.bed_r,
                               expected_1000C001=limits.heaters.bed_s >= row["vitrification_c"])
    if row["vitrification_c"] != 45:
        limits.issues["temperature_vitrification"] = dict(expected=45)
    info["material_audit"] = limits.material.finish(info["settings"], row["filament_mm"])
    info["object_xy"] = limits.xy.summary()
    if limits.leveling is not None:
        info["object_xy"]["level_area_mm"] = limits.leveling
    info["limit_issues"] = limits.finish(info["settings"], info["heights"])
    info["acceleration_mm_s2"] = limits.acceleration_report()
    return row


def read_plate(path, index, info, limits, version):
    if not path.name.lower().endswith(".gcode.3mf"):
        if index is not None:
            raise ValueError("Plate selection requires a sliced 3MF")
        return inspect_gcode(path, limits=limits, audit=info, expected_version=version)
    if path.stat().st_size > 2 * 1024**3:
        raise ValueError("Archive too large")
    with zipfile.ZipFile(path) as archive:
        members = archive.infolist()
        if len(members) > 16384:
            raise ValueError("Archive directory too large")
        plates = {}
        names = set()
        for member in members:
            name = member.filename
            match = re.fullmatch(r"Metadata/plate_([1-9][0-9]*)\.gcode(\.md5)?", name)
            if not match and name != "Metadata/slice_info.config":
                continue
            if (name != member.orig_filename or name in names or member.flag_bits & 1 or
                    member.compress_type not in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED)):
                raise ValueError("Duplicate or unsupported archive member")
            names.add(name)
            if match:
                if len(match[1]) > 3 or int(match[1]) > 256:
                    raise ValueError("Invalid plate number")
                if not match[2]:
                    if not 0 < member.file_size <= 512 * 1024**2:
                        raise ValueError("Invalid plate size")
                    plates[int(match[1])] = member
        if index is None and len(plates) == 1:
            index = next(iter(plates))
        if index not in plates:
            raise ValueError("Choose one of the available plates")
        member = plates[index]
        sidecar = member.filename + ".md5"
        expected = None
        if sidecar in names:
            if archive.getinfo(sidecar).file_size != 32:
                raise ValueError("Invalid plate checksum length")
            expected = archive.read(sidecar).decode("ascii").lower()
        info.update(plate=index, checksum_present=expected is not None)
        plate_report(archive, index, info)
        with archive.open(member) as stream:
            return inspect_gcode(path, limits=limits, audit=info, expected_version=version,
                                 lines=checked_lines(stream, member.file_size, expected, info))


def verify_copy(raw, archive, thermal, *, expect_timelapse=False, detail=None, version="2.5.5"):
    """Check a single-plate save, including non-command bytes and warning identity."""
    if raw.name.lower().endswith(".3mf") or not archive.name.lower().endswith(".gcode.3mf"):
        raise ValueError("Expected standalone G-code and its sliced archive")
    info = {}
    inspect_input(archive, None, info, version=version)
    if (info["plate"] != 1 or not info["checksum_present"] or
            info["payload_sha256"] != digest(raw)):
        raise ValueError("Archive does not contain an intact byte-identical plate 1")
    codes = sorted(info.get("timelapse_codes", []))
    if (info.get("report_plates") != 1 or info.get("outside") is not False
            or info.get("bed_warning_count") != int(thermal)
            or ((codes or expect_timelapse) and codes != ["1000C003", "10018003"])
            or info.get("warning_count") != int(thermal) + len(codes)):
        raise ValueError("Missing or unexpected plate report, limits or warnings")
    if detail is not None:
        detail["plate_fields"] = info["plate_fields"]
    return dict(byte_identical=True, checksum_present=True, outside=False,
                bed_warning_count=info["bed_warning_count"], timelapse_codes=codes)


def progress_difference(left, right):
    """Compare emitted P/R estimates at move boundaries, not measured execution times."""
    def describe(event):
        if event is None:
            return None
        section, moves, percent, minutes, line = event
        return dict(section=section, moves_before=moves, percent=percent, minutes=minutes, line=line)

    for index in range(max(len(left.events), len(right.events))):
        a = left.events[index] if index < len(left.events) else None
        b = right.events[index] if index < len(right.events) else None
        if a is None or b is None or a[:4] != b[:4]:
            return dict(update=index + 1, local=describe(a), desktop=describe(b))
    if left.truncated or right.truncated:
        return dict(truncated_after=len(left.events))
    return None


def changed_plate_fields(local, desktop):
    """Only disclose names of differing fields. None means no report pair was available."""
    if "plate_fields" not in local or "plate_fields" not in desktop:
        return None
    left, right = local["plate_fields"], desktop["plate_fields"]
    return sorted(key for key in left.keys() | right.keys()
                  if key not in left or key not in right or left[key] != right[key])


def compare_exports(ipad, desktop, *, ipad_plate=None, desktop_plate=None, host=False, templates=False,
                    simulator=False, desktop_kind=None, local_package=None, desktop_package=None, expect_timelapse=False,
                    desktop_version="2.5.5", local_version="2.5.5"):
    if not {local_version, desktop_version} <= {"2.5.4", "2.5.5"}:
        raise ValueError("Unsupported comparison version")
    if expect_timelapse and local_package is None and desktop_package is None:
        raise ValueError("Timelapse readback requires a companion archive")
    if host and simulator:
        raise ValueError("Ambiguous source")
    files = [path for path in (ipad, desktop, local_package, desktop_package) if path is not None]
    before = [snapshot(path) for path in files]
    if len({item[:2] for item in before}) != len(files):
        raise ValueError("Choose distinct comparison files")
    details = [{}, {}]
    machine = a1_inputs(RESOURCES / "profiles")["machine"] if templates else None
    rows = [inspect_input(ipad, ipad_plate, details[0], machine, local_version),
            inspect_input(desktop, desktop_plate, details[1], machine, desktop_version)]
    for index, (raw, package, key) in enumerate(((ipad, local_package, "local_copy"),
                                                  (desktop, desktop_package, "desktop_copy"))):
        if package is not None:
            detail = details[index]
            detail[key] = verify_copy(raw, package, detail["bed_warning"]["expected_1000C001"],
                                      expect_timelapse=expect_timelapse, detail=detail, version=rows[index]["version"])
    if before != [snapshot(path) for path in files]:
        raise ValueError("An input changed during comparison")
    left, right = rows
    fields = {
        "version": "version",
        "layer_count": "layers", "layer_heights": "heights_sha256", "material": "filament_mm",
        "motions": "motion_sha256", "commands": "commands_sha256", "settings": "settings_sha256",
        "bed_peak": "bed_peak_c", "vitrification": "vitrification_c",
    }
    differences = [name for name, key in fields.items() if left[key] != right[key]]
    plate_changes = changed_plate_fields(*details)
    if plate_changes:
        differences.append("plate_report")
    if details[0]["script_digest"] != details[1]["script_digest"]:
        differences.append("layer_scripts")
    a, b = [info["settings"] for info in details]
    # Do not publish machine templates, paths or values from user profiles.
    changed = sorted(key for key in a.keys() | b.keys() if a.get(key) != b.get(key))
    heights, reference = [info["heights"] for info in details]
    first = next((index for index, pair in enumerate(zip(heights, reference), 1)
                  if pair[0] != pair[1]), None)
    if first is None and len(heights) != len(reference):
        first = min(len(heights), len(reference)) + 1
    # Section zero precedes the first Z marker. Ignore section boundaries if
    # the complete stream matches, e.g. when only a comment was moved.
    sections = {}
    for column, field in enumerate(("commands", "motions")):
        if field not in differences:
            continue
        left_marks, right_marks = (info["checkpoints"] for info in details)
        sections[field] = next((i for i, (x, y) in enumerate(zip(left_marks, right_marks))
                                if x[column] != y[column]), min(len(left_marks), len(right_marks)))
    streams = [detail["streams"] for detail in details]
    groups = [name for name in streams[0] if streams[0][name] != streams[1][name]]
    if "commands" in differences and not groups:
        groups.append("interleaving")
    review = {}
    for platform, row, detail in zip(("host" if host else "simulator" if simulator else "ipad", "desktop"), rows, details):
        review[platform] = {key: row[key] for key in (
            "version", "layers", "filament_mm", "bed_peak_c", "vitrification_c", "thermal_review")}
        if machine is not None:
            # Compare the escaped config values, never execute embedded code.
            review[platform]["template_mismatches"] = [
                key for key in TEMPLATES
                if detail["settings"].get(key) != json.dumps(machine[key], ensure_ascii=False)[1:-1]
            ]
        review[platform]["warning_marker"] = detail.get("warning_marker", False)
        if platform == "desktop" and desktop_kind:
            review[platform]["declared_source"] = desktop_kind
        for key in ("local_copy", "desktop_copy", "bed_warning", "bed_warning_count", "progress", "acceleration_mm_s2", "object_xy", "layer_scripts", "material_audit", "heater_audit", "machine_sequences",
                    "limit_issues", "plate", "report", "outside", "warning_count", "timelapse_codes", "checksum_present"):
            if key in detail:
                review[platform][key] = detail[key]
    flagged = any(row.get("template_mismatches") or row["limit_issues"] or row["thermal_review"] or
                  row["bed_warning"]["expected_1000C001"] or row["warning_marker"] or row.get("warning_count") or
                  any(row.get(k, {}).get("timelapse_codes") for k in ("local_copy", "desktop_copy")) or
                  ("plate" in row and row.get("outside") is not False) for row in review.values())
    return dict(comparison="review" if differences or flagged else "matched",
                differences=differences, first_different_layer=first, changed_keys=changed,
                first_progress_difference=progress_difference(*(d["progress_trace"] for d in details)),
                first_different_section=sections, changed_command_groups=groups, changed_plate_fields=plate_changes,
                inputs=review, printer_limits_verified=False)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--ipad", type=Path)
    source.add_argument("--simulator", type=Path, help="Patched app on the iPad Simulator")
    source.add_argument("--host", type=Path, help="Label bridge output separately from real iPad output")
    parser.add_argument("--check-templates", action="store_true",
                        help="Check embedded A1 templates and emitted startup, layer and shutdown commands against the local catalog")
    parser.add_argument("--desktop", required=True, type=Path)
    parser.add_argument("--desktop-version", choices=("2.5.4", "2.5.5"), default="2.5.5",
                        help="Expected desktop header. Mixed versions always require review.")
    parser.add_argument("--local-version", choices=("2.5.4", "2.5.5"), default="2.5.5",
                        help="Set 2.5.4 only for historical exports through build 9.")
    parser.add_argument("--desktop-kind", choices=("gui", "cli"), help="Record user-declared source only")
    parser.add_argument("--expect-timelapse", action="store_true",
                        help="Require the two traditional timelapse records in each companion archive (stock Pyramid)")
    parser.add_argument("--desktop-package", type=Path, help="Verify a desktop sliced 3MF against its raw G-code")
    parser.add_argument("--local-package", type=Path, help="Verify a local sliced 3MF against its raw G-code")

    parser.add_argument("--ipad-plate", "--host-plate", type=int, help="One-based archive plate, required for multiple plates")
    parser.add_argument("--desktop-plate", type=int, help="One-based archive plate, required for multiple plates")
    args = parser.parse_args(argv)
    try:
        result = compare_exports(args.ipad or args.host or args.simulator, args.desktop, ipad_plate=args.ipad_plate,
                                 desktop_plate=args.desktop_plate, host=args.host is not None,
                                 templates=args.check_templates, simulator=args.simulator is not None,
                                 desktop_kind=args.desktop_kind, local_package=args.local_package, desktop_package=args.desktop_package,
                                 expect_timelapse=args.expect_timelapse, desktop_version=args.desktop_version,
                                 local_version=args.local_version)
    except (OSError, ValueError, OverflowError, KeyError, zipfile.BadZipFile, ET.ParseError, zlib.error, EOFError,
            NotImplementedError):
        print("Cannot compare. Check for distinct, complete A1 reference files with the expected OrcaSlicer versions, "
              "valid profiles and temperatures, archive integrity, plate numbers and any requested catalog.", file=sys.stderr)
        return 2
    print(json.dumps(result, indent=2, allow_nan=False))
    return 0 if result["comparison"] == "matched" else 1


if __name__ == "__main__":
    sys.exit(main())
