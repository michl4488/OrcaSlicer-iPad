# SPDX-License-Identifier: AGPL-3.0-only
"""Offline regression tests. No slicer, printer or network required."""
from contextlib import redirect_stdout
from hashlib import md5
from io import StringIO
import zipfile
import json
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from benchmark import compare, inspect_gcode, measure, read_phases, timed
from check import compare_profiles
from check_exports import compare_exports, main as check_files
from inputs import TEMPLATES, BED, PRESETS, PROCESS, complex_stl, digest, fixtures


def verify_mesh(path, expected_count):
    triangle = struct.Struct("<12fH")
    edges = set()
    volume6 = 0.
    with path.open("rb") as stream:
        _, count = struct.unpack("<80sI", stream.read(84))
        if count != expected_count:
            raise ValueError(f"{path.name} has {count} triangles")
        for _ in range(count):
            values = triangle.unpack(stream.read(50))
            a, b, c = values[3:6], values[6:9], values[9:12]
            for u, v in ((a, b), (b, c), (c, a)):
                if u == v or (u, v) in edges:
                    raise ValueError("Degenerate edge or inconsistent winding")
                if (v, u) in edges:
                    edges.remove((v, u))
                else:
                    edges.add((u, v))
            volume6 += sum(a[i] * (b[i-2] * c[i-1] - b[i-1] * c[i-2]) for i in range(3))
        if stream.read(1) or edges or not volume6 > 0:
            raise ValueError(f"{path.name} has trailing bytes, open edges or nonpositive volume")
    return volume6 / 6


class OfflineTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)

    def run_swift_checks(self, source, checks):
        if not shutil.which("swift"):
            self.skipTest("Swift interpreter unavailable")
        here = Path(__file__).resolve().parent
        code = (here / source).read_text()
        tests = (here / "tests" / checks).read_text()
        self.run_swift(code + "\n" + tests, here)

    def run_swift(self, program, here):
        # The Darwin interpreter can miss typed CocoaError catches. Exercise
        # compiled Foundation code there, as in the signed app and preflight.
        if sys.platform == "darwin":
            source = self.root / "main.swift"
            binary = self.root / "checks"
            source.write_text(program)
            subprocess.run(["swiftc", "-swift-version", "6", str(source), "-o", str(binary)],
                           check=True, timeout=45, cwd=here)
            subprocess.run([binary], check=True, timeout=45, cwd=here)
        else:
            subprocess.run(["swift", "-swift-version", "6", "-"], input=program,
                           text=True, check=True, timeout=45, cwd=here)

    def test_session_revision(self):
        self.run_swift_checks("SessionRevision.swift", "SessionRevisionChecks.swift")

    def test_plate_workflow(self):
        self.run_swift_checks("PlateWorkflow.swift", "PlateWorkflowChecks.swift")

    def test_bed_artwork(self):
        self.run_swift_checks("BedArtwork.swift", "BedArtworkChecks.swift")

    def test_desktop_profile_plan(self):
        self.run_swift_checks("DesktopProfiles.swift", "DesktopProfileChecks.swift")

    def test_desktop_settings(self):
        from stage_settings import update_schema
        options = [{"key": "extruder_printable_height", "max": 1000},
                   {"key": "retraction_distances_when_cut", "min": 10, "max": 18},
                   {"key": "belt_printer_infinite_y", "tooltip": "old"},
                   {"key": "unchanged", "min": 10}]
        source = """
        def = this->add("extruder_printable_height", coFloats);
        def->min = 0; def->max      = 214700; def->set_default_value(nullptr);
        def = this->add("retraction_distances_when_cut",coFloats);
        def->min = 0; def->max = 100; def->set_default_value(nullptr);
        def = this->add("belt_printer_infinite_y", coBool);
        def->tooltip = L("First "
                         "second."); def->set_default_value(nullptr);
        """
        update_schema(options, source)
        self.assertEqual([(o["min"], o["max"]) for o in options[:2]], [(0, 214700), (0, 100)])
        self.assertEqual(options[2]["tooltip"], "First second.")
        self.assertEqual(options[3], {"key": "unchanged", "min": 10})
        with self.assertRaises(ValueError):
            update_schema(options, source.replace("214700", "missing"))

    def test_simulator_evidence(self):
        from tests.SimulatorChecks import check_simulator
        check_simulator(self, self.root)

    def test_mac_doctor(self):
        from tests.DoctorChecks import exercise_doctor
        exercise_doctor(self, self.root)

    def test_object_query(self):
        self.run_swift_checks("ObjectBrowser.swift", "ObjectQueryChecks.swift")

    def test_device_check(self):
        self.run_swift_checks("DeviceCheck.swift", "DeviceCheckChecks.swift")

    def test_preview_layer_jump(self):
        self.run_swift_checks("PreviewLayerJump.swift", "PreviewLayerJumpChecks.swift")

    def test_source_navigation(self):
        self.run_swift_checks("GcodeNavigation.swift", "GcodeNavigationChecks.swift")

    def test_preview_moves(self):
        self.run_swift_checks("PreviewMoves.swift", "PreviewMoveChecks.swift")

    def test_preview_inspection(self):
        self.run_swift_checks("PreviewInspection.swift", "PreviewInspectionChecks.swift")

    def test_plate_files(self):
        self.run_swift_checks("PlateFiles.swift", "PlateFileChecks.swift")

    def test_preview_load_queue(self):
        self.run_swift_checks("PreviewLoadQueue.swift", "PreviewLoadChecks.swift")

    def test_preset_catalog(self):
        self.run_swift_checks("PresetCatalog.swift", "PresetCatalogChecks.swift")

    def test_preset_files(self):
        self.run_swift_checks("PresetFiles.swift", "PresetFilesChecks.swift")

    def test_relative_transform(self):
        self.run_swift_checks("RelativeTransform.swift", "RelativeTransformChecks.swift")

    def test_pencil_brush(self):
        self.run_swift_checks("PencilBrush.swift", "PencilBrushChecks.swift")

    def test_existing_models(self):
        expected = {"Cube": (12, 8000), "Pyramid": (6, 8000 / 3),
                    "Step": (44, 6000), "Hollow": (128, 8000 * 8 / 9)}
        models = list(fixtures(self.root))
        self.assertEqual({p.stem for p in models}, set(expected))
        for path in models:
            count, volume = expected[path.stem]
            self.assertAlmostEqual(verify_mesh(path, count), volume, delta=.01)

    def test_complex(self):
        path = self.root / "Complex.stl"
        complex_stl(path)
        verify_mesh(path, 500000)
        self.assertEqual(digest(path), "eff741acb16e750c4e3ab6b8b0563952a68b2b37d7bb7c15d710378987c258a5")

    def sample(self):
        # Minimal parser fixture, never used for measurements or printing.
        fields = dict(PROCESS, curr_bed_type=BED, printer_settings_id=PRESETS["machine"],
                      print_settings_id=PRESETS["process"], filament_settings_id=PRESETS["filament"],
                      nozzle_diameter="0.4", temperature_vitrification="45")
        fields.update(printable_area="0x0,256x0,256x256,0x256", printable_height="256",
                      bed_exclude_area="", gcode_flavor="marlin", use_relative_e_distances="1",
                      use_firmware_retraction="0", retraction_length="0.8", retract_restart_extra="0",
                      retraction_speed="30", deretraction_speed="30", close_fan_the_first_x_layers="1",
                      filament_diameter="1.75")
        for group, values in [
            ("speed", dict(x="500,200", y="500,200", z="30,30", e="30,30")),
            ("acceleration", dict(x=12000, y=12000, z=1500, e=5000, extruding=12000,
                                  retracting=5000, travel=9000)),
        ]:
            for axis, value in values.items():
                fields[f"machine_max_{group}_{axis}"] = value
        return ("; generated by OrcaSlicer 2.5.5 on test\n; CONFIG_BLOCK_START\n" +
                "".join(f"; {key} = {value}\n" for key, value in fields.items()) +
                "; CONFIG_BLOCK_END\nM201 X12000 Y12000 Z1500 E5000\nM203 X500 Y500 Z30 E30\n"
                "M204 P12000 R5000 T9000\nM83\nM106 S0\nM109 S220\nM140 S40\nM73 P0 R1\n; Z_HEIGHT: 0.2\nM73 L1\n; printing object fixture\nG1 X0 Y0\n"
                "G1 X1 Y2 E0.3\n; stop printing object fixture\nM140 S0\nM104 S0\nM73 P100 R0\n; filament used [mm] = 0.3\n")

    def test_export_copy(self):
        if not shutil.which("swift"):
            self.skipTest("Swift interpreter unavailable")
        here = Path(__file__).resolve().parent
        source = (here / "GcodeExport.swift").read_text()
        # Run the same Foundation checks used by the macOS preflight, in script mode.
        checks = (here / "ExportChecks.swift").read_text().replace("@main\n", "", 1)
        self.run_swift(source + "\n" + checks + "\ntry ExportChecks.main()\n", here)

    def test_export_checks(self):
        path = self.root / "parser.txt"
        for old, new in (("2.5.5", "2.5.4"), ("15%", "10%"), ("gyroid", "grid"),
                         ("enable_support = 0", "enable_support = 1"), (BED, "Cool Plate"),
                         ("CONFIG_BLOCK_END", ""), ("= 0.3", "= nan"), ("E0.3", ""),
                         ("M140 S40", "; M140 S65"), ("temperature_vitrification = 45", "")):
            with self.subTest(old=old):
                path.write_text(self.sample().replace(old, new))
                with self.assertRaises(ValueError):
                    inspect_gcode(path)

    def test_serialized_wipe_tower_coordinates(self):
        path = self.root / "plate.gcode"

        def parse(rows):
            path.write_text(self.sample().replace("; CONFIG_BLOCK_END", rows + "\n; CONFIG_BLOCK_END"))
            return inspect_gcode(path)["settings_sha256"]

        plain = "; wipe_tower_x = 15\n; wipe_tower_y = 220"
        repeated = "; wipe_tower_x = 15.000\n; wipe_tower_y = 220.000\n" + plain
        self.assertEqual(parse(plain), parse(repeated))
        for conflict in ["15.001", "15.00000000000000001", "15,20", "nan"]:
            with self.assertRaises(ValueError):
                parse(repeated.replace("15.000", conflict))
        with self.assertRaises(ValueError):
            parse("; nozzle_diameter = 0.400")

    def test_mac_gui_version_and_rounded_tower(self):
        ipad, mac = self.root / "ipad.gcode", self.root / "mac.gcode"
        # Mac Cube, 2026-12-30. GCode.cpp writes the plate before the config value.
        pair = "; wipe_tower_x = 18.085\n; wipe_tower_x = 18.0853\n"
        sample = self.sample().replace("; CONFIG_BLOCK_END", pair + "; CONFIG_BLOCK_END")
        ipad.write_text(sample.replace(pair, "; wipe_tower_x = 18.0853\n"))
        gui = sample.replace("2.5.5", "2.5.4")
        mac.write_text(gui)
        with self.assertRaises(ValueError):
            compare_exports(ipad, mac)
        with redirect_stdout(StringIO()) as output:
            status = check_files(["--ipad", str(ipad), "--desktop", str(mac), "--desktop-version", "2.5.4"])
        result = json.loads(output.getvalue())
        self.assertEqual((status, result["comparison"], result["differences"]), (1, "review", ["version"]))
        self.assertEqual(result["inputs"]["desktop"]["version"], "2.5.4")
        with self.assertRaises(ValueError):
            compare_exports(ipad, mac, local_version="2.5.4", desktop_version="2.5.4")
        current = ipad.read_text()
        ipad.write_text(current.replace("2.5.5", "2.5.4"))
        legacy = compare_exports(ipad, mac, local_version="2.5.4", desktop_version="2.5.4")
        self.assertEqual(legacy["comparison"], "matched")
        ipad.write_text(current)
        mac.write_text(sample)
        self.assertEqual(compare_exports(ipad, mac)["comparison"], "matched")
        for bad in (gui, sample.replace("18.0853", "18.0857"), sample.replace("18.0853", "18.0853,20"),
                    sample.replace(pair, pair + pair), sample.replace("enable_prime_tower = 0", "enable_prime_tower = 1"),
                    sample.replace("18.0853", "18.08530000001"), sample.replace(pair, "".join(reversed(pair.splitlines(True)))),
                    sample + "; generated by OrcaSlicer 2.5.5 on test\n"):
            mac.write_text(bad)
            with self.assertRaises(ValueError):
                compare_exports(ipad, mac)

    def test_bed_peak(self):
        path = self.root / "temperature.txt"
        for value, review in ((44, False), (45, True), (65, True)):
            path.write_text(self.sample() + f"M190 S{value}; wait\nM140 S0\n; M140 S100\n")
            row = inspect_gcode(path)
            self.assertEqual((row["bed_peak_c"], row["vitrification_c"]), (value, 45))
            self.assertEqual(row["thermal_review"], review)

    def test_existing_exports(self):
        ipad, desktop = self.root / "ipad.gcode", self.root / "mac.gcode"
        sample = self.sample()
        ipad.write_text(sample)
        desktop.write_text(sample.replace("on test", "on another day"))
        with patch("subprocess.run") as run, redirect_stdout(StringIO()) as output:
            result = check_files(["--ipad", str(ipad), "--desktop", str(desktop)])
            run.assert_not_called()
        report = json.loads(output.getvalue())
        self.assertEqual((result, report["comparison"]), (0, "matched"))
        self.assertFalse(report["printer_limits_verified"])
        self.assertNotIn(str(ipad), output.getvalue())
        with self.assertRaises(ValueError):
            compare_exports(ipad, ipad)
        for before, after, key in [
                ("G1 X1", "G1 X2", "motions"), ("Z_HEIGHT: 0.2", "Z_HEIGHT: 0.3", "layer_heights"),
                ("[mm] = 0.3", "[mm] = 0.2", "material"),
                ("; CONFIG_BLOCK_END", "; extra = private\n; CONFIG_BLOCK_END", "settings")]:
            desktop.write_text(sample.replace(before, after))
            report = compare_exports(ipad, desktop)
            self.assertIn(key, report["differences"])
            self.assertNotIn("private", json.dumps(report))
            if key == "layer_heights":
                self.assertEqual(report["first_different_layer"], 1)
        self.assertEqual(ipad.read_text(), sample)

    def test_export_sections(self):
        left, right = self.root / "left.gcode", self.root / "right.gcode"
        sample = self.sample() + "; Z_HEIGHT: 0.4\nN42 g1 X3 E0.2\n"
        left.write_text(sample)
        for variant, expected in [
            (sample.replace("S40", "S39"), {"commands": 0}),
            (sample.replace("X3", "X4"), {"commands": 2, "motions": 2}),
            (sample.replace("S40", "S39").replace("X3", "X4"), {"commands": 0, "motions": 2}),
            (sample.replace("X3", "X3 ; private"), {"commands": 2, "motions": 2}),
            (sample.replace("; Z_HEIGHT: 0.4\n", ""), {}),
            (sample + "; private\n", {}),
            (self.sample(), {"commands": 2, "motions": 2}),
        ]:
            right.write_text(variant)
            result = compare_exports(left, right)
            self.assertEqual(result["first_different_section"], expected)
            self.assertNotIn("private", json.dumps(result))
            if expected:
                self.assertEqual(result["comparison"], "review")

    def test_compare_sliced_3mf(self):
        machine = self.root / "private.gcode.3mf"
        plain = self.root / "desktop.gcode"
        plain.write_text(self.sample())
        first = self.sample().encode()
        third = self.sample().replace("G1 X1", "G1 X2").encode()
        report = ('<config><plate><metadata key="index" value="3"/><metadata key="outside" value="true"/>'
                  '<warning error_code="1000C001" msg="private"/></plate>'
                  '<plate><metadata key="outside" value="false"/><metadata key="index" value="1"/></plate></config>')
        with zipfile.ZipFile(machine, "w", zipfile.ZIP_DEFLATED) as z:
            z.writestr("Metadata/plate_1.gcode", first)
            z.writestr("Metadata/plate_1.gcode.md5", md5(first, usedforsecurity=False).hexdigest().upper())
            z.writestr("Metadata/plate_3.gcode", third)
            z.writestr("Metadata/slice_info.config", report)
            z.writestr("../never.gcode", b"invalid")
        with self.assertRaises(ValueError):
            compare_exports(machine, plain)
        with self.assertRaises(ValueError):
            compare_exports(machine, plain, ipad_plate=2)
        with self.assertRaises(ValueError):
            compare_exports(machine, plain, ipad_plate=1, desktop_plate=1)
        result = compare_exports(machine, plain, ipad_plate=1)
        self.assertEqual(result["comparison"], "matched")
        self.assertTrue(result["inputs"]["ipad"]["checksum_present"])
        self.assertFalse(result["inputs"]["ipad"]["warning_marker"])
        with redirect_stdout(StringIO()) as output:
            result = check_files(["--ipad", str(plain), "--desktop", str(machine), "--desktop-plate", "3"])
        self.assertEqual(result, 1)
        self.assertNotIn("private", output.getvalue())
        parsed = json.loads(output.getvalue())
        self.assertIn("motions", parsed["differences"])
        self.assertEqual(parsed["first_different_section"], {"commands": 1, "motions": 1})
        self.assertTrue(parsed["inputs"]["desktop"]["warning_marker"])
        self.assertTrue(parsed["inputs"]["desktop"]["outside"])
        self.assertEqual(set(self.root.iterdir()), {machine, plain})

    def test_desktop_pyramid_report(self):
        # Isolate the real desktop warning report from any toolpath differences.
        archive = self.root / "Pyramid.gcode.3mf"
        plain = self.root / "same.gcode"
        plain.write_text(self.sample())
        report = Path(__file__).parent / "tests/DesktopPyramid.xml"
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
            z.write(plain, "Metadata/plate_1.gcode")
            z.write(report, "Metadata/slice_info.config")
        result = compare_exports(plain, archive, host=True)
        self.assertEqual(result["differences"], [])
        self.assertEqual(result["comparison"], "review")
        self.assertFalse(result["printer_limits_verified"])
        plate = result["inputs"]["desktop"]
        self.assertEqual(plate["warning_count"], 3)
        self.assertTrue(plate["warning_marker"])
        self.assertEqual(plate["timelapse_codes"], ["10018003", "1000C003"])
        self.assertIs(plate["outside"], False)

    def test_local_engine_reuse(self):
        from engine_reuse import FRAMEWORK, key, record, reuse
        prior = self.root / "client.first"
        stage = self.root / "client.second"
        for folder in (prior, stage):
            for name in ("Bridge/engine-cxx/header", "upstream/orcaslicer/src/engine.cpp",
                         "upstream/orcaslicer/deps/OCCT/patch", "upstream/orcaslicer/version.inc",
                         "Sources/View.swift", "gmp.h", "mpfr.h"):
                item = folder / name
                item.parent.mkdir(parents=True, exist_ok=True)
                item.write_text(name)

        def fingerprint(folder, target="device", tools="Xcode A"):
            return key(folder, target, tools, "pin", "core", folder / "gmp.h", folder / "mpfr.h")

        binary = prior / FRAMEWORK / "ios-arm64/libOrcaBridgeCore.a"
        binary.parent.mkdir(parents=True)
        binary.write_bytes(b"fixture")
        record(prior, fingerprint(prior))
        (stage / "Sources/View.swift").write_text("new client")
        expected = fingerprint(stage)
        for different in (fingerprint(stage, "simulator"), fingerprint(stage, tools="Xcode B")):
            with self.assertRaises(ValueError):
                reuse(stage, different, prior)
        for name in ("Bridge/engine-cxx/header", "upstream/orcaslicer/src/engine.cpp",
                     "upstream/orcaslicer/deps/OCCT/patch", "mpfr.h"):
            (stage / name).write_text("changed")
            with self.assertRaises(ValueError):
                reuse(stage, fingerprint(stage), prior)
            (stage / name).write_text(name)
        binary.write_bytes(b"damaged")
        with self.assertRaises(ValueError):
            reuse(stage, expected, prior)
        self.assertFalse((stage / FRAMEWORK).exists())
        binary.write_bytes(b"fixture")
        reuse(stage, expected, prior)
        copied = stage / binary.relative_to(prior)
        self.assertEqual(copied.read_bytes(), binary.read_bytes())
        self.assertFalse(copied.samefile(binary))

    def test_local_archive_readback(self):
        raw = self.root / "local.gcode"
        desktop = self.root / "desktop.gcode"
        archive = self.root / "local.gcode.3mf"
        body = self.sample().replace("M140 S40", "M140 S65").encode()
        raw.write_bytes(body)
        desktop.write_bytes(body)
        warning = '<warning msg="bed_temperature_too_high_than_filament" level="3" error_code="1000C001"/>'

        def package(data, record):
            with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
                z.writestr("Metadata/plate_1.gcode", data)
                z.writestr("Metadata/plate_1.gcode.md5", md5(data, usedforsecurity=False).hexdigest())
                z.writestr("Metadata/slice_info.config", '<config><plate><metadata key="index" value="1"/>'
                           '<metadata key="outside" value="false"/>' + record + '</plate></config>')

        package(body, warning)
        out = StringIO()
        with redirect_stdout(out):
            self.assertEqual(check_files(["--simulator", str(raw), "--desktop", str(desktop),
                                          "--desktop-kind", "gui", "--local-package", str(archive)]), 1)
        result = json.loads(out.getvalue())
        self.assertEqual(result["comparison"], "review")
        self.assertEqual(set(result["inputs"]), {"simulator", "desktop"})
        self.assertEqual(result["inputs"]["desktop"]["declared_source"], "gui")
        self.assertTrue(result["inputs"]["simulator"]["local_copy"]["byte_identical"])
        for data, record in [(body + b"; additional comment\\n", warning), (body, ""), (body, warning * 2),
                             (body, warning.replace('level="3"', 'level="2"')),
                             (body, warning.replace('1000C001', '1000C003')),
                             (body, warning.replace('bed_temperature_too_high_than_filament', 'other'))]:
            package(data, record)
            with self.assertRaises(ValueError):
                compare_exports(raw, desktop, local_package=archive)

        # A second report can hide unrelated warnings even with just one G-code payload.
        package(body, warning + '</plate><plate><metadata key="index" value="2"/><warning msg="other"/>')
        with self.assertRaises(ValueError):
            compare_exports(raw, desktop, local_package=archive)

        regular = '<warning msg="not_support_traditional_timelapse" level="2" error_code="10018003"/>'
        legacy = '<warning msg="not_support_traditional_timelapse" level="3" error_code="1000C003"/>'
        package(body, warning + regular + legacy)
        result = compare_exports(raw, desktop, local_package=archive, expect_timelapse=True)
        self.assertEqual(result["comparison"], "review")
        self.assertCountEqual(result["inputs"]["ipad"]["local_copy"]["timelapse_codes"], ["10018003", "1000C003"])
        for records in ["", regular, legacy, regular * 2, regular + legacy * 2,
                        regular + legacy.replace('level="3"', 'level="2"'),
                        regular.replace('not_support_traditional_timelapse', 'other') + legacy]:
            package(body, warning + records)
            with self.assertRaises(ValueError):
                compare_exports(raw, desktop, local_package=archive, expect_timelapse=True)

        # A high wait alone requires review but cannot fabricate an S warning.
        wait = body.replace(b"M140 S65", b"M140 S40\nM190 R65")
        raw.write_bytes(wait)
        package(wait, "")
        result = compare_exports(raw, desktop, local_package=archive)
        self.assertTrue(result["inputs"]["ipad"]["thermal_review"])
        self.assertFalse(result["inputs"]["ipad"]["bed_warning"]["expected_1000C001"])
        self.assertEqual(result["comparison"], "review")
        package(wait, warning)
        with self.assertRaises(ValueError):
            compare_exports(raw, desktop, local_package=archive)

    def test_desktop_package_pair(self):
        # Exercise the parser with synthetic payloads and the real 2.5.4 warning layout.
        local, desktop = self.root / "local.gcode", self.root / "desktop.gcode"
        left, right = self.root / "local.gcode.3mf", self.root / "desktop.gcode.3mf"
        local.write_text(self.sample().replace("M140 S40", "M140 S65"))
        desktop.write_bytes(local.read_bytes() + b"; separate file\n")
        report = (Path(__file__).parent / "tests/DesktopPyramid.xml").read_text()

        def save(path, raw, xml):
            body = raw.read_bytes()
            with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as archive:
                archive.writestr("Metadata/plate_1.gcode", body)
                archive.writestr("Metadata/plate_1.gcode.md5", md5(body, usedforsecurity=False).hexdigest())
                archive.writestr("Metadata/slice_info.config", xml)

        save(left, local, report)
        save(right, desktop, report)
        self.assertEqual(compare_exports(left, right)["changed_plate_fields"], [])
        self.assertIsNone(compare_exports(local, right)["changed_plate_fields"])
        changed = report.replace('layer_ranges="0 97"', 'layer_ranges="1 97"')
        save(right, desktop, changed)
        self.assertEqual(compare_exports(left, right)["changed_plate_fields"], ["layer_filaments"])
        changed = report.replace("1039", "1035").replace("GFA00", "private-tray")
        save(right, desktop, changed)
        with redirect_stdout(StringIO()) as output:
            status = check_files(["--simulator", str(local), "--desktop", str(desktop),
                                  "--local-package", str(left), "--desktop-package", str(right),
                                  "--desktop-kind", "gui", "--expect-timelapse"])
        self.assertEqual(status, 1)
        result = json.loads(output.getvalue())
        self.assertTrue(result["inputs"]["desktop"]["desktop_copy"]["byte_identical"])
        self.assertEqual(result["changed_plate_fields"], ["filament.tray_info_idx", "prediction"])
        self.assertIn("plate_report", result["differences"])
        self.assertNotIn("private-tray", output.getvalue())
        for raw, xml in [(local, report), (desktop, report.replace("1000C001", "other")),
                         (desktop, report.replace('level="3"', 'level="1"')),
                         (desktop, report.replace('outside" value="false', 'outside" value="true'))]:
            save(right, raw, xml)
            with self.assertRaises(ValueError):
                compare_exports(local, desktop, local_package=left, desktop_package=right, expect_timelapse=True)
        with self.assertRaises(ValueError):
            compare_exports(local, desktop, local_package=left, desktop_package=left)

    def test_selected_plate_timelapse(self):
        machine = self.root / "warnings.gcode.3mf"
        plain = self.root / "desktop.gcode"
        plain.write_text(self.sample())
        pair = ('<warning msg="not_support_traditional_timelapse" level="2" error_code ="10018003" />'
                '<warning msg="not_support_traditional_timelapse" level="3" error_code ="1000C003" />')

        def archive(warnings, orphan=""):
            with zipfile.ZipFile(machine, "w", zipfile.ZIP_DEFLATED) as z:
                for plate in (1, 3):
                    z.writestr(f"Metadata/plate_{plate}.gcode", self.sample())
                z.writestr("Metadata/slice_info.config", '<config>' + orphan +
                           '<plate><metadata key="index" value="3"/><metadata key="outside" value="false"/>' +
                           warnings + '</plate><plate><metadata key="index" value="1"/>'
                           '<metadata key="outside" value="false"/></plate></config>')

        archive(pair)
        first = compare_exports(machine, plain, ipad_plate=1)
        self.assertEqual(first["comparison"], "matched")
        self.assertEqual(first["inputs"]["ipad"]["timelapse_codes"], [])
        for records, expected, count in [
            (pair, ["10018003", "1000C003"], 2),
            (pair.replace('level="2"', 'level="3"'), ["1000C003"], 2),
            (pair.replace("1000C003", "1000C001"), ["10018003"], 2),
            (pair.replace("not_support_traditional_timelapse", "private"), [], 2),
            (pair + '<warning msg="private" level="7" error_code="private"/>', ["10018003", "1000C003"], 3)
        ]:
            with self.subTest(records=records):
                archive(records)
                result = compare_exports(plain, machine, desktop_plate=3)
                self.assertEqual(result["comparison"], "review")
                detail = result["inputs"]["desktop"]
                self.assertEqual(detail["timelapse_codes"], expected)
                self.assertEqual(detail["warning_count"], count)
                self.assertEqual(detail["warning_marker"], "1000C001" in records)
                self.assertNotIn("private", json.dumps(result))
        for warnings, extra in [(pair, "<warning/>"), ("<wrapper>" + pair + "</wrapper>", ""),
                                ("<warning/>" * 257, ""), ("<plate/>", "")]:
            archive(warnings, extra)
            with self.assertRaises(ValueError):
                compare_exports(machine, plain, ipad_plate=1)

    def test_archive_review_and_integrity(self):
        path = self.root / "plate.gcode.3mf"
        plain = self.root / "reference.gcode"
        content = self.sample().encode()
        plain.write_bytes(content)
        member = "Metadata/plate_2.gcode"
        header = '<plate><metadata key="index" value="2"/><metadata key="outside" value="false"/>'
        for info in (None, "<config>" + header + '<warning error_code="other"/></plate></config>'):
            with zipfile.ZipFile(path, "w") as z:
                z.writestr(member, content)
                if info:
                    z.writestr("Metadata/slice_info.config", info)
            report = compare_exports(path, plain)
            self.assertEqual(report["comparison"], "review")
            self.assertFalse(report["differences"])
            self.assertEqual(report["inputs"]["ipad"]["plate"], 2)
        for key, value in [(member + ".md5", "0" * 32),
                           ("Metadata/slice_info.config", "<config>" + (header + "</plate>") * 2 + "</config>"),
                           ("Metadata/slice_info.config", "<!DOCTYPE config><config/>"),
                           ("Metadata/plate_257.gcode", content)]:
            with zipfile.ZipFile(path, "w") as z:
                z.writestr(member, content)
                z.writestr(key, value)
            with self.assertRaises(ValueError):
                compare_exports(path, plain)
        with zipfile.ZipFile(path, "w") as z:
            z.writestr(member, content)
        path.write_bytes(path.read_bytes().replace(b"G1 X1", b"G1 X2"))
        with self.assertRaises(zipfile.BadZipFile):
            compare_exports(path, plain)

    def test_conditional_xy_join(self):
        left, right = self.root / "host.gcode", self.root / "reference.gcode"

        def inspect(block, after):
            commands = ("G1 X250 Y2\n; SKIPPABLE_START\n" + block +
                        "\n; SKIPPABLE_END\n" + after + "\n; stop printing")
            text = self.sample().replace("; stop printing", commands)
            for path in (left, right):
                path.write_text(text)
            report = compare_exports(left, right, host=True)
            self.assertEqual(report["comparison"], "review")
            return report["inputs"]["host"]["limit_issues"]

        park = "M622 J1\nG1 X0 Y2\nM623"
        # Skipping the park leaves X250. A relative +10 may reach X260.
        for move in ("G91\nG1 X10", "G1 Y120", "G2 X5 Y5 I1 J1", "G1 X5 Y5 E1"):
            self.assertIn("xy_unknown", inspect(park, move))
        self.assertNotIn("xy_unknown", inspect(park, "G1 X100 Y2\nG91\nG1 X10"))
        self.assertNotIn("xy_unknown", inspect(park, "G1 X100\nG91\nG1 X10"))
        self.assertNotIn("xy_unknown", inspect("G1 X250 Y2", "G91\nG1 X1"))
        self.assertIn("xy_outside", inspect(park, "G1 X257 Y2"))
        self.assertIn("xy_outside", inspect(park, "G1 Y257"))
        self.assertIn("xy_outside", inspect("G1 Y0", "G1 X-1"))
        self.assertIn("script_xy_unknown", inspect("M622 J1\n" + park + "\nG91\nG1 X10\nG90\nM623", "G1 X100 Y2"))
        self.assertIn("script_coordinate_mode", inspect("M622 J1\nG91\nM623", "G90\nG1 X1 Y1"))
        for block in ("M623", "M622 J1", "M622 J1\n" * 17 + "M623\n" * 17):
            self.assertIn("script_branch_structure", inspect(block, "G1 X1 Y1"))

    def test_a1_park_and_probe_locations(self):
        left, right = self.root / "left.gcode", self.root / "right.gcode"
        commands = ["; SKIPPABLE_START", "; SKIPTYPE: timelapse", "M622 J1", "G1 X-48.2", "G1 X0",
                    "M623", "; SKIPTYPE: head_wrap_detect", "M622 J1", "G0 X261 Y250", "G39 S1", "M623",
                    "; SKIPPABLE_END", "; stop printing"]
        text = self.sample().replace("; stop printing", "\n".join(commands))
        left.write_text(text)
        right.write_text(text)
        info = compare_exports(left, right, host=True)["inputs"]["host"]
        paths = info["object_xy"]["conditional_paths"]
        self.assertEqual(paths["timelapse"]["xy_outside"], info["limit_issues"]["script_xy_outside"])
        for name, issue, code in [("timelapse", "xy_outside", "G1 X-48.2"),
                                  ("head_wrap_detect", "xy_outside", "G0 X261 Y250"),
                                  ("head_wrap_detect", "xy_unknown", "G39 S1")]:
            self.assertEqual(paths[name][issue]["line"], text.splitlines().index(code) + 1)

    def test_conditional_coordinate_modes(self):
        left, right = self.root / "left.gcode", self.root / "right.gcode"
        for original, optional, move in [
            ("G91", "G90", "G1 X10 Y10"),
            ("G20", "G21", "G1 X10 Y10"),
            ("G18", "G17", "G1 X10 Y10\nG2 I2"),
            ("G90.1", "G91.1", "G1 X10 Y10\nG2 I2"),
        ]:
            for reset in (False, True):
                with self.subTest(original=original, reset=reset):
                    commands = [original, "; SKIPPABLE_START", "M622 J1", optional, "M623",
                                "; SKIPPABLE_END", *([optional] if reset else []), move, "; stop printing"]
                    text = self.sample().replace("; stop printing", "\n".join(commands))
                    left.write_text(text)
                    right.write_text(text)
                    issues = compare_exports(left, right, host=True)["inputs"]["host"]["limit_issues"]
                    self.assertIn("script_coordinate_mode", issues)
                    self.assertEqual("xy_unknown" in issues, not reset)

    def test_bed_leveling_area(self):
        left, right = self.root / "host.gcode", self.root / "desktop.gcode"
        sample = self.sample()
        right.write_text(sample)
        area = "G29 A1 X116.05 Y116.05 I23.9 J23.9"
        for command in [area, "G29 A1 X255 Y0 I2 J1", "G29 A1 X1 Y1 I0 J1", area + "\n" + area]:
            left.write_text(sample.replace("M83", "M83\nG29.2 S1\n" + command + "\nG29.1 Z-0.02"))
            info = compare_exports(left, right, host=True)["inputs"]["host"]
            self.assertEqual("level_area" in info["limit_issues"], command != area)
            if command == area:
                self.assertEqual(info["object_xy"]["level_area_mm"],
                                 dict(x=116.05, y=116.05, width=23.9, depth=23.9))
        for command in ["G28", area]:
            left.write_text(sample.replace("M73 L1", "M73 L1\n" + command))
            info = compare_exports(left, right, host=True)["inputs"]["host"]
            self.assertIn("unexpected_calibration", info["limit_issues"])

    def test_xy_envelope(self):
        left, right = self.root / "left.gcode", self.root / "right.gcode"
        for code, issue in [
            ("G1 X256 Y256", None),
            ("N42 g1 x256.001", "xy_outside"),
            ("G91\nG1 X-2", "xy_outside"),
            ("G1 X1 Y2\nG3 X1 Y6 I0 J2", None),
            ("G1 X1 Y2\nG2 X1 Y6 I0 J2", "xy_outside"),
            ("G1 X255 Y10\nG3 I1 J0 P1 Z1", "xy_outside"),
            ("G1 X254 Y10\nG3 I1 J0 P1 Z1", None),
            ("G18\nG2 I1 J0", "xy_unknown"),
            ("G2 X2 Y3 R2", "xy_unknown"),
            ("G2 X3 Y5 I1 J0", "xy_unknown"),
            ("G92 X10", "xy_unknown"),
            ("G20\nG1 X20", "xy_unknown"),
            ("; SKIPPABLE_START\nG1 X-48.2\nG1 X0\n; SKIPPABLE_END", "script_xy_outside"),
            ("; SKIPPABLE_START\nG39 S1\n; SKIPPABLE_END", "script_xy_unknown"),
            ("; SKIPPABLE_START\nG39 S1\n; SKIPPABLE_END\nG1 X-3 Y1", "xy_outside"),
            ("; SKIPPABLE_START", "script_markers"),
        ]:
            with self.subTest(code=code):
                content = self.sample().replace("; stop printing", code + "\n; stop printing")
                left.write_text(content)
                right.write_text(content)
                result = compare_exports(left, right)
                row = result["inputs"]["ipad"]
                self.assertEqual(result["comparison"], "review" if issue else "matched")
                if issue:
                    self.assertIn(issue, row["limit_issues"])
        left.write_text(self.sample().replace("; printing object fixture", "; omitted"))
        self.assertIn("object_markers", compare_exports(left, right)["inputs"]["ipad"]["limit_issues"])

    def test_heater_audit(self):
        left, right = self.root / "host.gcode", self.root / "desktop.gcode.3mf"

        def check(data):
            left.write_text(data)
            with zipfile.ZipFile(right, "w", zipfile.ZIP_DEFLATED) as archive:
                archive.writestr("Metadata/plate_1.gcode", data)
                archive.writestr("Metadata/slice_info.config", '<config><plate><metadata key="index" value="1"/>'
                                 '<metadata key="outside" value="false"/></plate></config>')
            report = compare_exports(left, right, host=True)
            host, desktop = report["inputs"].values()
            self.assertEqual(host["heater_audit"], desktop["heater_audit"])
            self.assertEqual(host["limit_issues"], desktop["limit_issues"])
            self.assertEqual(report["differences"], [])
            self.assertEqual(report["comparison"], "review" if host["limit_issues"] else "matched")
            return host

        data = self.sample().replace("M109 S220", "M109 S25 H140\nN2 m109 s220 h300")
        row = check(data)
        self.assertEqual(row["heater_audit"], dict(first_layer_targets_c=dict(bed=40, nozzle=220),
                         nozzle_peak_c=220, final_layer_off=dict(bed=True, nozzle=True)))
        self.assertFalse(row["limit_issues"])
        for old, new, issue in [
            ("s220 h300", "S300", "nozzle_target"), ("S40", "S66", "bed_target"),
            ("s220 h300", "S220 H301", "heater_syntax"), ("s220 h300", "S220 S0", "heater_syntax"),
            ("s220 h300", "SNaN", "heater_syntax"), ("s220 h300", "S210", "heater_start"),
            ("M104 S0", "", "nozzle_shutdown"), ("M140 S0", "", "bed_shutdown"),
            ("M104 S0", "M622 J1\nM104 S0\nM623", "nozzle_shutdown"),
            ("M104 S0", "M104 S0\nM104 S180\nM104 S0", "heater_restart"),
            ("M104 S0", "M104 S0\nM622 J1\nM104 S180\nM623", "conditional_heater"),
            ("G1 X0 Y0", "M104 S0\nG1 X0 Y0", "heater_off_in_object"),
            ("M73 L1", "M73 L1\nM140 S0", "object_after_shutdown"),
            ("M104 S0", "M623\nM104 S0", "machine_guards"),
        ]:
            with self.subTest(new=new):
                self.assertIn(issue, check(data.replace(old, new))["limit_issues"])
        altered = data.replace("S40", "S65").replace("vitrification = 45", "vitrification = 99")
        row = check(altered)
        self.assertTrue(row["thermal_review"])
        self.assertIn("temperature_vitrification", row["limit_issues"])

    def test_material_audit(self):
        left, right = self.root / "host.gcode", self.root / "desktop.gcode"
        def check(data):
            for path in (left, right):
                path.write_text(data)
            result = compare_exports(left, right, host=True)
            self.assertEqual(result["differences"], [])
            row = result["inputs"]["host"]
            self.assertEqual(result["comparison"], "review" if row["limit_issues"] else "matched")
            return row

        sample = self.sample().replace("G1 X1 Y2", "G1 E-.5 F1800\nG1 X2 E-.3 F9000\nG1 E.8 F1800\nG1 X1 Y2")
        row = check(sample)
        self.assertEqual(row["limit_issues"], {})
        self.assertEqual(row["material_audit"]["max_retraction_mm"], 0.8)
        self.assertEqual(row["material_audit"]["restores"], 1)
        for before, after, issue in [
            ("E-.5", "E-.6", "retraction_length"), ("E.8 F1800", "E.7 F1800", "retraction_restore"),
            ("G1 E.8 F1800", "", "retraction_unrestored"), ("F1800", "F1801", "stationary_e_feed"),
            ("G1 E-.5", "G20\nG1 E-.5", "extrusion_units"),
            ("M83", "M82", "extrusion_mode"), ("E-.5", "E-.5 E0", "extrusion_syntax"),
            ("E-.5", "ENaN", "extrusion_syntax"), ("E0.3", "E3", "filament_total"),
            ("retraction_speed = 30", "retraction_speed = 40", "retraction_speed"),
            ("M106 S0", "M106 S0\nM106 P2 S256", "fan_range"),
            ("M106 S0", "M106 P4 S120", "fan_range"), ("M106 S0", "M106 S0 S0", "fan_syntax"),
            ("M106 S0", "M106S255", "fan_syntax"), ("M106 S0", "M106 S1", "deposition_fan"),
            ("M73 P100", "M106 S255\nM73 P100", "fan_shutdown"),
            ("M83", "M623\nM83", "startup_guards"),
        ]:
            with self.subTest(after=after):
                self.assertIn(issue, check(sample.replace(before, after))["limit_issues"])

        startup = "M83\nG1 E50 F200\nG0 X128 E8 F900\nM622 J1\nG0 X128 E10 F900\nM623"
        data = sample.replace("M83", startup).replace("[mm] = 0.3", "[mm] = 18.3")
        row = check(data)
        self.assertEqual(set(row["limit_issues"]), {"conditional_filament_review"})
        self.assertEqual(row["material_audit"]["startup_xy_mm"], 8)
        self.assertEqual(row["material_audit"]["conditional_startup_xy_mm"], 10)
        self.assertEqual(row["material_audit"]["layer_xy_mm"], 0.3)

        later = "M106 P2 S255\nM106 S201\n; Z_HEIGHT: 0.4\nM73 L2\nG1 X2 Y3 E.2\nM107\nM140 S0"
        row = check(sample.replace("M140 S0", later).replace("[mm] = 0.3", "[mm] = 0.5"))
        self.assertEqual(row["limit_issues"], {})
        self.assertEqual(row["material_audit"]["peak_deposition_pwm"], 201)
        self.assertEqual(row["material_audit"]["final_part_pwm"], 0)

    def test_pinned_end_lift(self):
        from a1_machine import machine_commands
        lift = """{if (max_layer_z + 100.0) < 256}
G1 Z{max_layer_z + 100.0} F600
G1 Z{max_layer_z +98.0}
{else}
G1 Z256 F600
G1 Z256
{endif}"""
        self.assertEqual(machine_commands(lift, 155.8, 0), ["G1 Z255.8 F600", "G1 Z253.8"])
        self.assertEqual(machine_commands(lift, 156, 0), ["G1 Z256 F600", "G1 Z256"])
        self.assertIsNone(machine_commands("G1 X{unexpected}", 20, 128))
        self.assertIsNone(machine_commands(lift.replace("{endif}", ""), 20, 128))

    def test_conditional_script_audit(self):
        # Compact independent fixture for sparse checkouts without system profiles.
        template = """; SKIPPABLE_START
M1002 judge_flag timelapse_record_flag
M622 J1
G1 Z{max_layer_z + 0.4}
G1 X0 Y{first_layer_center_no_wipe_tower[1]} F18000
G1 X-48.2 F3000
G1 X0 F18000
M623
{if layer_num == 2}
G0 X261 Y250 F20000
G39 S1
{endif}
{if !in_head_wrap_detect_zone}
M622 J1
{if layer_num > 2}
G39.3 S1
{endif}
M623
{endif}
; SKIPPABLE_END"""
        machine = dict.fromkeys(TEMPLATES, "; fixture")
        machine["time_lapse_gcode"] = template
        machine["machine_start_gcode"] = """M140 S[bed_temperature_initial_layer_single]
{if (filament_type[initial_no_support_extruder] == "PLA") && (nozzle_diameter != 0.2)}
M109 S220 H300
{else}
M109 S250
{endif}
M83
G1 E50 F200
G29 A1 X{first_layer_print_min[0]} Y{first_layer_print_min[1]} I{first_layer_print_size[0]} J{first_layer_print_size[1]}
M1002 set_filament_type:{filament_type[initial_no_support_extruder]}"""
        machine["machine_end_gcode"] = """G1 Z{max_layer_z + 0.4} F900
G1 X0 Y{first_layer_center_no_wipe_tower[1]} F18000
M140 S0
M106 S0
M106 P2 S0
M106 P3 S0
M104 S0
{if (max_layer_z + 100.0) < 256}
G1 Z{max_layer_z + 100.0} F600
{else}
G1 Z256 F600
{endif}
M400
M18 X Y Z"""
        prefix, body = self.sample().split("; CONFIG_BLOCK_END")
        prefix += ("; print_sequence = by layer\n; spiral_mode = 0\n; filament_type = PLA\n"
                   "; nozzle_temperature = 220\n; nozzle_temperature_initial_layer = 220\n"
                   "; textured_plate_temp = 65\n; textured_plate_temp_initial_layer = 65\n")
        prefix += "".join(f"; {key} = {json.dumps(value)[1:-1]}\n" for key, value in machine.items())
        prefix += "; CONFIG_BLOCK_END" + body.partition("M83")[0]
        startup = ("M205 X9.00 Y9.00 Z3.00 E3.00\nM140 S65\nM109 S220 H300\nM83\nG1 E50 F200\n"
                   "G29 A1 X116 Y116 I24 J24\nM1002 set_filament_type:PLA\nM106 P3 S200\n"
                   "G90\nG21\nM83\nM981 S1 P20000\nM106 S0\nM73 P0 R1\n")
        shutdown = ("\nM106 S0\nM981 S0 P20000\nG1 Z1.2 F900\nG1 X0 Y128 F18000\nM140 S0\nM106 S0\n"
                    "M106 P2 S0\nM106 P3 S0\nM104 S0\nG1 Z100.8 F600\nM400\nM18 X Y Z\n"
                    "M73 P100 R0\n; filament used [mm] = 1.2\n")

        def fixture(mass=True):
            rows = []
            for n, z in enumerate(("0.6", "0.8", "1", "1.2"), 1):
                rows.extend([f"; Z_HEIGHT: {n / 5}", f"M73 L{n}", "; printing object fixture",
                             "G1 X4 Y4", "G1 X5 Y5 E0.3", "; SKIPPABLE_START", "M1002 judge_flag timelapse_record_flag",
                             "M622 J1", f"G1 Z{z}", "G1 X0 Y128 F18000", "G1 X-48.2 F3000 ; park",
                             "G1 X0 F18000", f"M73 P{n} R1", "M623"])
                if n == 3:
                    rows.extend(["G0 X261 Y250 F20000", "G39 S1"])
                if mass:
                    rows.append("M622 J1")
                    if n > 3:
                        rows.append("G39.3 S1")
                    rows.append("M623")
                rows.extend(["; SKIPPABLE_END", "G1 X5 Y5", "; stop printing object fixture"])
            return prefix + startup + "\n".join(rows) + shutdown

        left, right = self.root / "host.gcode.3mf", self.root / "desktop.gcode"
        data = fixture()
        right.write_text(data)
        with patch("check_exports.a1_inputs", return_value={"machine": machine}):
            def compare(content):
                with zipfile.ZipFile(left, "w", zipfile.ZIP_DEFLATED) as archive:
                    archive.writestr("Metadata/plate_1.gcode", content)
                report = compare_exports(left, right, host=True, templates=True)
                self.assertEqual(report["comparison"], "review")
                self.assertFalse(report["printer_limits_verified"])
                self.assertNotIn("private", json.dumps(report))
                return report["inputs"]["host"], report["differences"]

            for mass in (True, False):
                row, diff = compare(fixture(mass))
                self.assertEqual("layer_scripts" in diff, not mass)
                self.assertEqual(row["machine_sequences"], dict(startup=True, shutdown=True))
                self.assertEqual(row["layer_scripts"], dict(blocks=4, template_matches=4,
                                 mass_check_branch=mass, timelapse_parks=4, probe_positions=1,
                                 g39=1, g39_3=int(mass)))
                self.assertEqual(set(row["limit_issues"]), {"conditional_firmware_review",
                                 "script_xy_outside", "script_xy_unknown"})
            def change(before, after):
                commands = data[len(prefix):]
                self.assertIn(before, commands)
                return prefix + commands.replace(before, after, 1)

            for before, after, phase in [
                ("E50 F200", "E60 F200", "startup"),
                ("S220 H300", "S250", "startup"),
                ("X116 Y116 I24", "X250 Y116 I24", "startup"),
                ("M106 P3 S200", "M106 P3 S255", "startup"),
                ("M106 P2 S0", "", "shutdown"),
                ("M106 P3 S0", "M106 P3 S180", "shutdown"),
                ("M981 S0", "M981 S1", "shutdown"),
                ("Z1.2 F900", "Z1.4 F900", "shutdown"),
                ("Z100.8 F600", "Z256 F600", "shutdown"),
                ("M18 X Y Z", "M18 X Y", "shutdown"),
                ("M18 X Y Z", "M18 X Y Z\nM104 S180", "shutdown"),
            ]:
                with self.subTest(before=before, after=after):
                    row, _ = compare(change(before, after))
                    self.assertFalse(row["machine_sequences"][phase])
                    self.assertIn(phase + "_sequence", row["limit_issues"])
                    self.assertEqual(row["template_mismatches"], [])

            for before, after in [
                ("M622 J1", "M622 J0"), ("G1 Z1.2", "G1 Z1.1"),
                ("M73 P1 R1", "M73 L1"), ("G1 Z0.6", "G1 Z@Z"), ("Y128", "Y130"), ("Y128", "Y300"),
                ("X-48.2", "X-49"), ("X261", "X262"), ("G39 S1", "G39.3 S1"),
                ("G39.3 S1", "G392 S0"), ("G39 S1", "M1002 private"),
                ("M623\n; SKIPPABLE_END", "; SKIPPABLE_END"),
                ("M622 J1\nG39.3 S1\nM623\n", ""),
            ]:
                with self.subTest(before=before, after=after):
                    row, diff = compare(change(before, after))
                    self.assertIn("script_commands", row["limit_issues"])
                    self.assertIn("layer_scripts", diff)
            row, _ = compare(change("; SKIPPABLE_START", "G91\n; SKIPPABLE_START"))
            self.assertIn("script_coordinate_mode", row["limit_issues"])
            row, _ = compare(change("; SKIPPABLE_START", ""))
            self.assertIn("script_coverage", row["limit_issues"])
            row, _ = compare(data + "G39.3 S1\n")
            self.assertIn("unmarked_probe", row["limit_issues"])

    def test_disabled_progress_layer_notices(self):
        left = self.root / "host.gcode"
        right = self.root / "reference.gcode"
        disabled = self.sample().replace("; CONFIG_BLOCK_END", "; disable_m73 = 1\n; CONFIG_BLOCK_END")
        disabled = disabled.replace("M73 P0 R1\n", "").replace("M73 P100 R0\n", "")
        disabled = disabled.replace("; stop printing", "; Z_HEIGHT: 0.4\nG1 X2 Y2\n; stop printing")
        for content, incomplete in [(disabled, True), (disabled.replace("M73 L1\n", ""), False),
                                    (disabled.replace("G1 X2 Y2", "M73 L2\nG1 X2 Y2"), False)]:
            left.write_text(content)
            right.write_text(content)
            report = compare_exports(left, right, host=True)
            self.assertEqual("M73_incomplete" in report["inputs"]["host"]["limit_issues"], incomplete)
            if incomplete:
                self.assertEqual(report["comparison"], "review")

    def test_progress_placement(self):
        left, right = self.root / "host.gcode", self.root / "desktop.gcode"
        sample = self.sample().replace("G1 X1 Y2", "M73 P50 R1\nG1 X1 Y2")
        left.write_text(sample)
        right.write_text(sample.replace("M73 P50 R1", "; comment\nN10 m73 r1 p50"))
        self.assertIsNone(compare_exports(left, right)["first_progress_difference"])
        right.write_text(sample.replace("M73 P50 R1", "M73 P50 R0"))
        delta = compare_exports(left, right)["first_progress_difference"]
        self.assertEqual((delta["update"], delta["local"]["minutes"], delta["desktop"]["minutes"]), (2, 1, 0))
        right.write_text(sample.replace("G1 X0 Y0\nM73 P50 R1", "M73 P50 R1\nG1 X0 Y0"))
        report = compare_exports(left, right)
        self.assertEqual(report["changed_command_groups"], ["interleaving"])
        delta = report["first_progress_difference"]
        self.assertEqual((delta["local"]["moves_before"], delta["desktop"]["moves_before"]), (1, 0))
        right.write_text(sample.replace("M73 P100 R0", ""))
        self.assertIsNone(compare_exports(left, right)["first_progress_difference"]["desktop"])

    def test_progress_audit(self):
        left, right = self.root / "host.gcode", self.root / "desktop.gcode"
        sample = self.sample()
        right.write_text(sample)
        for replacement, issue in [
            ("M73 P0 R2", None),
            ("N3 m73 r1 p0", None),
            ("M73 P2 R1", "M73_start"),
            ("M73 P0 R1\nM73 P51 R0\nM73 P50 R0", "M73_regression"),
            ("M73 P0 R1\nM73 P1 R2", "M73_regression"),
            ("M73 P0 R1\nM73 P100 R1", "M73_range"),
            ("M73 P0 R1\nM73 P101 R0", "M73_range"),
            ("M73 P0 R1 R0", "M73_syntax"),
            ("M73P0 R1", "M73_syntax"),
        ]:
            with self.subTest(replacement=replacement):
                left.write_text(sample.replace("M73 P0 R1", replacement))
                report = compare_exports(left, right, host=True)
                self.assertEqual(report["comparison"], "review")
                self.assertEqual(report["changed_command_groups"], ["M73"] if replacement != "M73P0 R1" else ["M73", "other"])
                expected = {issue} if issue else set()
                if issue == "M73_syntax":
                    expected.add("M73_start")
                if "P101" in replacement:
                    expected.add("M73_regression")
                self.assertEqual(set(report["inputs"]["host"]["limit_issues"]), expected)
        for before, after, issue in [
            ("M73 P100 R0", "", "M73_incomplete"),
            ("M73 L1", "M73 L2", "M73_layer"),
            ("M73 L1", "M73 L1\nM73 L1", "M73_layer"),
            ("M73 L1", "", "M73_incomplete"),
            ("; CONFIG_BLOCK_END", "; disable_m73 = 1\n; CONFIG_BLOCK_END", "M73_disabled"),
        ]:
            left.write_text(sample.replace(before, after))
            self.assertIn(issue, compare_exports(left, right)["inputs"]["ipad"]["limit_issues"])
        left.write_text(sample.replace("M73 L1", "M73 L1\nM73.2 R1"))
        self.assertEqual(compare_exports(left, right)["changed_command_groups"], ["other"])
        left.write_text(sample.replace("M73 P0 R1\n; Z_HEIGHT: 0.2", "; Z_HEIGHT: 0.2")
                        .replace("M140 S40", "M73 P0 R1\nM140 S40"))
        self.assertEqual(compare_exports(left, right)["changed_command_groups"], ["interleaving"])

    def test_host_template_review(self):
        left, right = self.root / "host.gcode", self.root / "desktop.gcode.3mf"
        templates = {key: 'private "script"\n' + key for key in TEMPLATES}
        fields = "".join(f"; {key} = {json.dumps(value)[1:-1]}\n" for key, value in templates.items())
        data = self.sample().replace("; CONFIG_BLOCK_END", fields + "; CONFIG_BLOCK_END")
        with zipfile.ZipFile(right, "w") as archive:
            archive.writestr("Metadata/plate_1.gcode", data)
        with patch("check_exports.a1_inputs", return_value={"machine": templates}):
            left.write_text(data)
            with redirect_stdout(StringIO()) as output:
                status = check_files(["--host", str(left), "--desktop", str(right), "--check-templates"])
            self.assertEqual(status, 1)  # Missing plate report still requires review.
            report = json.loads(output.getvalue())
            self.assertNotIn("ipad", report["inputs"])
            self.assertNotIn("private", output.getvalue())
            for row in report["inputs"].values():
                self.assertEqual(row["template_mismatches"], [])
            left.write_text(data.replace("private", "modified", 1))
            report = compare_exports(left, right, host=True, templates=True)
            self.assertEqual(report["inputs"]["host"]["template_mismatches"], [TEMPLATES[0]])
            duplicate = self.root / "identical.gcode"
            duplicate.write_bytes(left.read_bytes())
            self.assertEqual(compare_exports(left, duplicate, templates=True)["comparison"], "review")
            left.write_text(self.sample())
            self.assertEqual(compare_exports(left, right, templates=True)["inputs"]["ipad"]["template_mismatches"],
                             list(TEMPLATES))

    def test_acceleration_provenance(self):
        left, right = self.root / "host.gcode", self.root / "desktop.gcode"
        stock = self.sample() + "M204 S9000\n"
        cli = stock.replace("X12000 Y12000", "X6000 Y6000").replace("T9000", "T12000")
        for axis in ("x", "y", "travel"):
            key = "machine_max_acceleration_" + axis
            cli = cli.replace(f"{key} = " + ("9000" if axis == "travel" else "12000"), f"{key} = 6000,6000")
        left.write_text(stock)
        right.write_text(cli)
        result = compare_exports(left, right, host=True)
        a, b = [result["inputs"][key] for key in ("host", "desktop")]
        self.assertEqual(a["acceleration_mm_s2"]["signature"], "catalog")
        self.assertEqual(a["acceleration_mm_s2"]["peak_shared_s"], 9000)
        self.assertFalse(a["limit_issues"])
        self.assertEqual(b["acceleration_mm_s2"]["signature"], "cli_reduction")
        self.assertEqual(b["acceleration_mm_s2"]["initial"], dict(x=6000, y=6000, travel=12000))
        self.assertEqual(b["limit_issues"]["initial_M204_T"], dict(declared=6000, emitted=12000))
        self.assertIn("declared_M204_S", b["limit_issues"])
        self.assertEqual(result["comparison"], "review")

        for source, issue in [
            (stock.replace("X12000", "X6000"), "initial_M201_X"),
            (stock.replace("M201 X", "G28\nM201 X"), "late_machine_limits"),
            (stock.replace("T9000", "T7000"), "initial_M204_T"),
            (stock.replace("M203 X", "G01 X1\nM203 X"), "late_machine_limits"),
        ]:
            with self.subTest(issue=issue):
                left.write_text(source)
                right.write_text(source)
                result = compare_exports(left, right)
                self.assertEqual(result["comparison"], "review")
                self.assertIn(issue, result["inputs"]["desktop"]["limit_issues"])

    def test_reduced_cli_limits(self):
        left, right = self.root / "host.gcode", self.root / "desktop.gcode"
        desktop = self.sample().replace("machine_max_acceleration_travel = 9000",
                                        "machine_max_acceleration_travel = 6000")
        for path in (left, right):
            path.write_text(desktop + "M204 S8000\n")
        report = compare_exports(left, right)
        self.assertEqual(report["comparison"], "review")
        self.assertEqual(report["differences"], [])
        issues = report["inputs"]["desktop"]["limit_issues"]
        for axis in ("S", "T"):
            self.assertEqual(issues["declared_M204_" + axis]["limit"], 6000)

    def test_reference_limits(self):
        left, right = self.root / "host.gcode", self.root / "reference.gcode"
        for before, after, issue in [
            ("M203 X500", "N4 m203 x500.1", "M203_X"),
            ("M201 X12000", "M201 X12001", "M201_X"),
            ("T9000", "T12000", "M204_T"),
            ("T9000", "T9000 T100", "M204_syntax"),
            ("T9000", "Tnan", "M204_syntax"),
            ("T9000", "", "missing_limits"),
            ("G1 X1", "M204 S10000\nG1 X1", "M204_S"),
            ("G1 X1", "M203X510\nG1 X1", "unparsed_limit"),
            ("Z_HEIGHT: 0.2", "Z_HEIGHT: 256.01", "layer_height_limit"),
            ("printable_height = 256", "printable_height = 300", "printable_height"),
            ("; bed_exclude_area = ", "; omitted", "bed_exclude_area"),
            ("256x256", "257x256", "printable_area"),
            ("machine_max_speed_x = 500", "machine_max_speed_x = 600", "machine_max_speed_x"),
        ]:
            with self.subTest(issue=issue):
                for path in (left, right):
                    path.write_text(self.sample().replace(before, after))
                result = compare_exports(left, right)
                self.assertEqual(result["differences"], [])
                self.assertEqual(result["comparison"], "review")
                for row in result["inputs"].values():
                    self.assertIn(issue, row["limit_issues"])
        for path in (left, right):
            path.write_text(self.sample() + "M201.2 K1.0\n; M203 X999\nM204 S9000\n")
        archive = self.root / "limits.gcode.3mf"
        with zipfile.ZipFile(archive, "w") as z:
            z.writestr("Metadata/plate_1.gcode", left.read_text() + "M204 T12000\n")
        result = compare_exports(archive, right)
        self.assertFalse(result["inputs"]["desktop"]["limit_issues"])
        detail = result["inputs"]["ipad"]["limit_issues"]["M204_T"]
        self.assertEqual(detail["section"], 1)
        self.assertEqual(detail["line"], len(left.read_text().splitlines()) + 1)

    def test_a1_bed_warning_source(self):
        left, right = self.root / "host.gcode", self.root / "desktop.gcode"
        for command, peak, wait, expected in [
            ("M190 R65", 40, 65, False), ("M140 S45", 45, None, True),
            ("M190 S44.95", 44, None, False), ("M190 S44.999999", 45, None, True),
            ("M140 S65\nM190 R70\nM140 S0", 65, 70, True),
        ]:
            with self.subTest(command=command):
                for path in (left, right):
                    path.write_text(self.sample().replace("M140 S40", "M140 S40\n" + command))
                result = compare_exports(left, right, host=True)
                self.assertEqual(result["inputs"]["host"]["bed_warning"],
                                 dict(peak_s_c=peak, peak_r_c=wait, expected_1000C001=expected))
                if expected or wait:
                    self.assertEqual(result["comparison"], "review")

    def test_reference_warnings(self):
        paths = [self.root / name for name in ("ipad.gcode", "desktop.gcode")]
        for line in ["M190 R45.5", "; warning 1000C001", "m140 s45", "N12 M190 R45"]:
            for path in paths:
                path.write_text(self.sample() + line + "\nM140 S0\n")
            report = compare_exports(*paths)
            self.assertEqual(report["comparison"], "review")
            self.assertEqual(report["differences"], [])
            if "45.5" in line:
                self.assertEqual(report["inputs"]["ipad"]["bed_peak_c"], 45.5)
        for line in ["M190 SNaN", "M140 S50 R70", "M140 S-5", "M140S60", "M190 Rinf", "G1\0X2"]:
            paths[0].write_text(self.sample() + line + "\n")
            with self.assertRaises(ValueError):
                compare_exports(*paths)

    def test_desktop_review(self):
        def cli(command, folder, diagnose):
            (folder / "plate_1.gcode").write_text(self.sample().replace("M140 S40", "M140 S65"))
            return {"exit_code": 0}

        with patch("benchmark.timed", side_effect=cli):
            for diagnose in (False, True):
                folder = self.root / str(diagnose)
                args = folder, "Cube", "desktop", "fixture", self.root
                if diagnose:
                    row = measure(*args, diagnose=True)
                    self.assertTrue(row["thermal_review"])
                    self.assertEqual(row["exit_code"], 0)
                    self.assertNotIn("critical_warnings", row)
                else:
                    with self.assertRaisesRegex(RuntimeError, "temperature requires review"):
                        measure(*args)
                self.assertTrue((folder / "plate_1.gcode.blocked").is_file())
                self.assertFalse((folder / "plate_1.gcode").exists())

    def test_profile_copy(self):
        original = self.root / "original"
        system = self.root / "system"
        for root in (original, system):
            (root / "vendor").mkdir(parents=True)
            (root / "vendor/process.json").write_bytes(b"{}")
        (original / "unused.png").write_bytes(b"")
        with redirect_stdout(StringIO()):
            compare_profiles(system, original)
        with self.assertRaisesRegex(SystemExit, "missing or unexpected"):
            compare_profiles(system, original, with_pom=True)
        copy = system / "vendor/process.json"
        copy.write_bytes(b"[]")
        with self.assertRaisesRegex(SystemExit, "modified profile"):
            compare_profiles(system, original)
        copy.rename(system / "wrong.json")
        with self.assertRaisesRegex(SystemExit, "missing or unexpected"):
            compare_profiles(system, original)

    def test_phase_boundaries(self):
        path = self.root / "phases.json"
        phases = dict(abi=45, tbb_limit=1, arena_slots=1, apply_validate_s=.1, print_process_s=.6,
                      export_finalize_s=.3, slice_export_s=1., print_process_cpu_s=.45)
        path.write_text(json.dumps(phases))
        self.assertAlmostEqual(read_phases(path, "serial")["print_process_mean_cpu_cores"], .75)
        for key, value in (("arena_slots", 2), ("tbb_limit", 2), ("print_process_s", 0), ("export_finalize_s", -.1),
                           ("apply_validate_s", .2), ("slice_export_s", float("nan"))):
            with self.subTest(key=key):
                path.write_text(json.dumps({**phases, key: value}))
                with self.assertRaises(ValueError):
                    read_phases(path, "serial")

    def test_critical_exit(self):
        command = [sys.executable, "-c", "raise SystemExit(3)"]
        with self.assertRaises(RuntimeError):
            timed(command, self.root)
        self.assertEqual(timed(command, self.root, diagnose=True)["exit_code"], 3)
        with self.assertRaises(RuntimeError):
            timed([sys.executable, "-c", "raise SystemExit(1)"], self.root, diagnose=True)

    def test_command_drift(self):
        path = self.root / "parser.txt"
        report = self.root / "test.jsonl"
        rows = []
        for mode, line in (("serial", self.sample()), ("auto", self.sample().replace("G1 X1", "G1 X2"))):
            path.write_text(line)
            rows.append(dict(inspect_gcode(path), platform="fixture", device="fixture", mode=mode,
                             model="test", boundary="test", engine="test", inputs_sha256="test",
                             executable_sha256="test", repetition=1, repetitions=1))
        with redirect_stdout(StringIO()):
            report.write_text("".join(json.dumps(row) + "\n" for row in rows))
            self.assertEqual(compare([report]), 1)
            rows[1] = dict(rows[0], mode="auto")
            report.write_text("".join(json.dumps(row) + "\n" for row in rows))
            self.assertEqual(compare([report]), 0)
            rows[1]["thermal_review"] = True
            report.write_text("".join(json.dumps(row) + "\n" for row in rows))
            self.assertEqual(compare([report]), 1)
            rows[1].pop("thermal_review")
            rows[1]["critical_warnings"] = 1
            report.write_text("".join(json.dumps(row) + "\n" for row in rows))
            self.assertEqual(compare([report]), 1)
            rows[1]["repetitions"] = 2
            report.write_text("".join(json.dumps(row) + "\n" for row in rows))
            with self.assertRaises(ValueError):
                compare([report])


if __name__ == "__main__":
    unittest.main()
