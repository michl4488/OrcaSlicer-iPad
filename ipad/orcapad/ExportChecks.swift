// SPDX-License-Identifier: AGPL-3.0-only
// Run on the Mac before compiling the device engine.
import Foundation

@main
struct ExportChecks {
    static func checkTimelapse() {
        let code = "not_support_traditional_timelapse"
        for id in ["10018003", "1000C003"] {
            for critical in [true, false] {
                for gcode in [true, false] {
                    let recognized = TimelapseReview.identifier(
                        critical: critical, gcode: gcode, code: code, message: id, detail: "")
                    precondition(recognized == (critical && gcode ? id : nil))
                }
            }
            precondition(TimelapseReview.identifier(critical: true, gcode: true, code: code,
                                                      message: id, detail: "extra") == nil)
            precondition(TimelapseReview.identifier(critical: true, gcode: true, code: "other",
                                                      message: id, detail: "") == nil)
            let warning = LocalExportWarning(critical: true, gcode: true, code: code, message: id)
            precondition(warning == .traditionalTimelapse(id) && BedWarningDisplay.shows(warning, hidden: true))
        }
        precondition(TimelapseReview.identifier(critical: true, gcode: true, code: code,
                                                  message: "1000C001", detail: "") == nil)
        for (mode, tower, sparse, expected) in [
            ("0", "0", "0", "Traditional"), ("1", "0", "0", "Enable the prime tower"),
            ("1", "0", "1", "turn off No sparse layers"), ("1", "1", "1", "Turn off No sparse layers"),
            ("1", "1", "0", "Slice the plate again"), ("2", "1", "0", "unavailable")
        ] {
            let config = ["timelapse_type": mode, "enable_prime_tower": tower,
                          "wipe_tower_no_sparse_layers": sparse]
            precondition(Set(config.keys) == TimelapseReview.keys)
            precondition(TimelapseReview.guidance(config).contains(expected))
        }
        precondition(TimelapseReview.guidance([:]).contains("unavailable"))
    }

    static func main() throws {
        checkTimelapse()
        try checkPackage()
        try checkBedReview()
        try checkComparison()
        try checkAcceleration()
        try checkProgress()
        try checkXY()
        try checkLayerComparison()
        let bedCode = "bed_temperature_too_high_than_filament"
        func critical(_ code: String, _ id: String, gcode: Bool = true) -> LocalExportWarning {
            LocalExportWarning(critical: true, gcode: gcode, code: code, message: id)
        }
        let bed = critical(bedCode, "1000C001")
        let tip = LocalExportWarning(critical: false, gcode: false, code: "", message: "")
        precondition(bed == .bedTemperature && tip == .advisory)
        let blockers = [
            critical(bedCode, "1000C001", gcode: false), critical("unknown", "1000C001"),
            critical(bedCode, ""), critical(bedCode, "1000C002"), critical("", ""),
            critical("toolpath_outside", "A toolpath is outside the printable area."),
            critical("gcode_check_failed", "Check the printable area, height, exclusion zones and print weight limits."),
            critical("filament_plate_conflict", "A filament is incompatible with the selected plate."),
            critical("not_support_traditional_timelapse", "10018003", gcode: false),
            critical("not_support_traditional_timelapse", "1000C002"),
            LocalExportWarning(critical: true, gcode: true, code: "not_support_traditional_timelapse",
                               message: "1000C003", detail: "unexpected")
        ]
        precondition(blockers.allSatisfy { $0 == .blocking })
        let suite = "ipad-orca-warning-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let mixed = [bed, tip, bed] + blockers
        precondition(BedWarningDisplay.statusNote([bed], defaults: defaults) == " · 1 warning(s)")
        defaults.set(true, forKey: BedWarningDisplay.key)
        let reopened = UserDefaults(suiteName: suite)!
        let hidden = reopened.bool(forKey: BedWarningDisplay.key)
        precondition(hidden && BedWarningDisplay.statusNote([bed, bed], defaults: reopened).isEmpty)
        let visible = mixed.filter { BedWarningDisplay.shows($0, hidden: hidden) }
        precondition(visible == [tip] + blockers)
        precondition(BedWarningDisplay.statusNote(mixed, defaults: reopened) ==
                     BedWarningDisplay.statusNote(visible, defaults: reopened))
        precondition(GcodeExport.blocker(current: true, singlePlate: true, warnings: mixed, bytes: 42) != nil)
        reopened.set(false, forKey: BedWarningDisplay.key)
        precondition(BedWarningDisplay.statusNote([bed], defaults: defaults) == " · 1 warning(s)")
        precondition(mixed.allSatisfy { BedWarningDisplay.shows($0, hidden: false) })
        print("Bed warning display passed default, hide, reopen, mixed warning and restore checks.")
        let regular = critical("not_support_traditional_timelapse", "10018003")
        let legacy = critical("not_support_traditional_timelapse", "1000C003")
        let pyramid = [bed, regular, legacy]
        let allowed: [[LocalExportWarning]] = [[], [tip], [bed], [bed, tip], [bed, bed],
                                                 pyramid, [legacy, regular], [regular, tip, legacy]]
        let incomplete = [[regular], [legacy], [regular, regular], [legacy, legacy], pyramid + [regular]]
        let denied = incomplete + blockers.flatMap { [[$0], [bed, $0], [$0, bed], pyramid + [$0]] }
        for warnings in allowed {
            precondition(GcodeExport.reviewed(warnings, acknowledged: true))
            precondition(GcodeExport.reviewed(warnings, acknowledged: false) == !warnings.contains(regular))
        }
        for warnings in denied {
            precondition(!GcodeExport.reviewed(warnings, acknowledged: true))
        }
        var cases = 0
        for current in [false, true] {
            for single in [false, true] {
                for warnings in allowed + denied {
                    for bytes: Int64 in [-1, 0, 1] {
                        let reason = GcodeExport.blocker(
                            current: current, singlePlate: single, warnings: warnings, bytes: bytes
                        )
                        precondition((reason == nil) == (current && single && allowed.contains(warnings) && bytes == 1))
                        cases += 1
                    }
                }
            }
        }
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        precondition(!GcodeExport.matchesReport(file, bytes: 4))
        try Data("test".utf8).write(to: file)
        precondition(GcodeExport.matchesReport(file, bytes: 4))
        precondition(!GcodeExport.matchesReport(file, bytes: 5))
        precondition(!GcodeExport.matchesReport(file, bytes: 0))
        let link = file.appendingPathExtension("link")
        defer { try? FileManager.default.removeItem(at: link) }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        precondition(!GcodeExport.matchesReport(link, bytes: 4))
        precondition(!GcodeExport.matchesReport(file.deletingLastPathComponent(), bytes: 4))
        precondition(GcodeExport.filename("  Part A.GCODE ") == "Part A.gcode")
        precondition(GcodeExport.filename("Brücke 2.5") == "Brücke 2.5.gcode")
        for bad in ["", "  ", ".", "..", ".hidden", "../part", "/tmp/file", "a\\b", "a:b",
                    "a\nb", "part.gcode.GCODE", "test.", String(repeating: "é", count: 125)] {
            precondition(GcodeExport.filename(bad) == nil)
        }
        // The reported A1 combination should survive local copy and readback unchanged.
        let slice = Data("; CONFIG_BLOCK_START\n; temperature_vitrification = 45\n; CONFIG_BLOCK_END\nM140 S65\nM190 S65\nM140 S0\n".utf8)
        let count = Int64(slice.count)
        try slice.write(to: file)
        let review = try GcodeComparison.inspectBed(file, bytes: count)
        precondition(review.threshold(for: 0) == 45 && review.setpoints.peak?.celsius == 65)
        guard GcodeExport.blocker(current: true, singlePlate: true, warnings: [bed], bytes: count) == nil else {
            preconditionFailure("1000C001 alone prevented local export")
        }
        _ = try verifyCopy(source: file, bytes: count, payload: slice)
        let preserved = try Data(contentsOf: file)
        precondition(preserved == slice)
        let bytes: Int64 = 131_079
        let payload = Data(repeating: 65, count: Int(bytes))
        try payload.write(to: file)
        let short = try? GcodeCopy.prepare(source: file, name: "Part", bytes: bytes - 1)
        precondition(short == nil)
        let invalid = try? GcodeCopy.prepare(source: file, name: "../Part", bytes: bytes)
        precondition(invalid == nil)
        let folder = try verifyCopy(source: file, bytes: bytes, payload: payload)
        precondition(!FileManager.default.fileExists(atPath: folder.path))
        let original = try Data(contentsOf: file)
        precondition(original == payload)
        print("G-code export passed \(cases) policy cases, name and file checks, copy comparison and cleanup.")
    }

    private static func checkPackage() throws {
        for name in ["Part", " Part.GCODE ", "Part.gcode.3mf", "Part.GCODE.3MF"] {
            precondition(GcodeExport.filename(name, format: .sliced3mf) == "Part.gcode.3mf")
            precondition(GcodeExport.filename(name) == "Part.gcode")
        }
        let limit = String(repeating: "a", count: 245)
        precondition(GcodeExport.filename(limit, format: .sliced3mf)?.utf8.count == 255)
        for name in ["", ".3mf", "a.3mf", "a.gcode.gcode.3mf", "../x", "a:b", limit + "a"] {
            precondition(GcodeExport.filename(name, format: .sliced3mf) == nil)
        }
        let payload = Data([80, 75, 3, 4, 17, 0])
        var folder: URL?
        let short = try? GcodeCopy.package(name: "Plate") { url in
            folder = url.deletingLastPathComponent()
            try payload.write(to: url)
            return Int64(payload.count + 1)
        }
        guard let folder else { preconditionFailure("Missing package folder") }
        precondition(short == nil && !FileManager.default.fileExists(atPath: folder.path))
        let item = try GcodeCopy.package(name: "Brücke.gcode") { url in
            try payload.write(to: url)
            return Int64(payload.count)
        }
        precondition(item.url.lastPathComponent == "Brücke.gcode.3mf")
        let saved = item.url.deletingLastPathComponent().appendingPathComponent("saved.gcode.3mf")
        try payload.write(to: saved)
        let match = try item.checkSaved(saved)
        precondition(match == .match)
        try payload.dropLast().write(to: saved)
        let mismatch = try item.checkSaved(saved)
        precondition(mismatch == .differentSize(Int64(payload.count - 1)))
        print("Sliced 3MF naming, cleanup and saved archive readback passed.")
    }

    private static func checkBedReview() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        func inspect(_ text: String) throws -> BedReview {
            let data = Data(text.utf8)
            try data.write(to: file)
            return try GcodeComparison.inspectBed(file, bytes: Int64(data.count))
        }

        let config = """
        ; CONFIG_BLOCK_START
        ; curr_bed_type = Textured PEI Plate
        ; gcode_flavor = marlin
        ; temperature_vitrification = "45",,70;0;bad
        ; CONFIG_BLOCK_END
        """
        let commands = """
        ; M140 S900
        M140 S40 ; M190 S500
        N4 m190s65.5*12
        M190 R90
        M1400 S600
        M104 S230
        M140 S0
        """
        let report = try inspect((commands + "\n" + config).replacingOccurrences(of: "\n", with: "\r\n"))
        precondition(report.plate == "Textured PEI Plate" && report.flavor == "marlin")
        precondition(report.setpoints.count == 3 && report.setpoints.first?.celsius == 40)
        precondition(report.setpoints.peak == BedReview.Target(command: "M190 S", celsius: 65.5, line: 3))
        precondition(report.setpoints.last?.celsius == 0 && report.setpoints.last?.line == 7)
        precondition(report.waits.count == 1 && report.waits.peak?.celsius == 90 && report.unresolved == 0)
        precondition(report.thresholds == [45, nil, 70, nil, nil])
        precondition(report.threshold(for: 2) == 70 && report.threshold(for: 5) == nil)
        precondition(BedReview.slots(["2\n0", "2\n-1\n256\nX"]) == [0, 2])
        let a1 = """
        M140 S65
        M190 S65
        M140 S0
        ; CONFIG_BLOCK_START
        ; curr_bed_type = Textured PEI Plate
        ; printer_settings_id = Bambu Lab A1 0.4 nozzle
        ; filament_settings_id = "Bambu PLA Basic @BBL A1"
        ; textured_plate_temp_initial_layer = 65
        ; textured_plate_temp = 65
        ; temperature_vitrification = 45
        ; CONFIG_BLOCK_END
        """
        let sliced = try inspect(a1)
        let pla = sliced.assessment(for: 0)
        precondition(sliced.printer == "Bambu Lab A1 0.4 nozzle" && sliced.filament == "Bambu PLA Basic @BBL A1")
        precondition(pla.first == 65 && pla.later == 65 && pla.difference == 20 && pla.explanation.contains("matches"))
        let custom = try inspect("M140 S75\n" + a1)
        precondition(custom.assessment(for: 0).explanation.contains("exceeds both"))
        let equal = try inspect(a1.replacingOccurrences(of: "S65", with: "S45.9"))
        precondition(equal.assessment(for: 0).difference == 0 && equal.assessment(for: 0).explanation.contains("reaches"))
        let macro = try inspect("M140 S{bed}\n" + a1)
        precondition(macro.assessment(for: 0).target == nil)
        let otherPlate = try inspect(a1.replacingOccurrences(of: "Textured PEI Plate", with: "Cool Plate"))
        precondition(otherPlate.assessment(for: 0).first == nil && otherPlate.assessment(for: 0).later == nil)
        let multi = try inspect(a1.replacingOccurrences(of: " = 65", with: " = 65,0,,50")
            .replacingOccurrences(of: " = 45", with: " = 45,45,,70"))
        precondition(multi.assessment(for: 1).first == nil && multi.assessment(for: 2).later == nil)
        precondition(multi.assessment(for: 3).first == 50 && multi.assessment(for: 3).difference == -5)
        let repeated = try inspect(a1 + "\n" + a1)
        precondition(repeated.printer == nil && repeated.filament == nil && repeated.assessment(for: 0).first == nil)
        let unknown = try inspect("M140 S{bed}\nM190 S60 R65\nM140 S-5\nM190 SNaN\nM140 R50\nM140\n; temperature_vitrification = 13")
        precondition(unknown.unresolved == 6 && unknown.thresholds.isEmpty && unknown.setpoints.count == 0)
        let incomplete = try inspect("; CONFIG_BLOCK_START\n; temperature_vitrification = 50\n")
        precondition(incomplete.thresholds.isEmpty)
        let duplicate = try inspect(config + "\n" + config)
        precondition(duplicate.plate == nil && duplicate.thresholds.isEmpty)
        let boundary = try inspect(config + "\n;" + String(repeating: "a", count: 65531 - config.utf8.count) + "\nM140 H0 S55")
        precondition(boundary.threshold(for: 0) == 45 && boundary.setpoints.peak?.celsius == 55)
        let stale = try? GcodeComparison.inspectBed(file, bytes: 42)
        precondition(stale == nil)
        print("Bed review passed command, profile, slot, block boundary and stale file checks.")
    }

    private static func checkLayerComparison() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("plate.gcode")
        let reference = root.appendingPathComponent("reference.gcode")
        func layers(_ a: String, _ b: String) throws -> GcodeComparison.LayerReport {
            try Data(a.utf8).write(to: source)
            try Data(b.utf8).write(to: reference)
            return try GcodeComparison.compareLayers(source: source, bytes: Int64(a.utf8.count), reference: reference)
        }
        let first = "; Z_HEIGHT: 0.2\nG1 X1\n"
        let second = "; Z_HEIGHT: 0.4\nG1 X2\n"
        let extra = try layers(first + "G1 X3\n" + second, first + second)
        precondition(extra.changed == 1 && extra.rows.count == 1)
        let item = extra.rows[0]
        precondition(item.id == 1 && item.leftCount == 2 && item.rightCount == 1)
        precondition(item.first?.ordinal == 2 && item.first?.reference == "End of section")
        func jump(_ n: Int, _ z: Float) -> Int? {
            GcodeComparison.previewIndex(item, layerCount: n, markerCount: 2, height: { _ in z })
        }
        precondition(jump(2, 0.2) == 0 && jump(3, 0.2) == nil && jump(2, 0.3) == nil)
        let changed = try layers("G28\n" + first + first, first + first + "G1 X4")
        precondition(changed.rows.map(\.id) == [0, 2])
        let missing = try layers(first, first + second)
        precondition(missing.rows.count == 1 && missing.rows[0].id == 2 && missing.rows[0].leftZ == nil)
        precondition(missing.heightDifferences == 1 && missing.firstHeightDifference == 2)
        let progress = try layers("M73 P0 R2\n" + first + second, first + "M73 P0 R2\n" + second)
        precondition(progress.changed == 2 && progress.heightDifferences == 0 && progress.firstHeightDifference == nil)
        let empty = try layers(first + "; Z_HEIGHT: 0.3\n" + second, first + "; Z_HEIGHT: 0.35\n" + second)
        precondition(empty.changed == 1 && empty.rows[0].first == nil && empty.rows[0].leftZ == 0.3)
        let cap = try layers(String(repeating: first, count: 101), String(repeating: second, count: 101))
        precondition(cap.changed == 101 && cap.rows.count == 100)
        let late = try layers(String(repeating: first, count: 100) + second,
                              String(repeating: first + "M204 S9000\n", count: 100) + first)
        precondition(late.rows.count == 100 && late.heightDifferences == 1 && late.firstHeightDifference == 101)
        do {
            _ = try GcodeComparison.compareLayers(source: source, bytes: 1, reference: reference)
            preconditionFailure("Accepted stale iPad slice")
        } catch let failure as CocoaError { precondition(failure.code == .fileReadCorruptFile) }
        let config = "; CONFIG_BLOCK_START\n; curr_bed_type = Textured PEI\n; notes = private\n; CONFIG_BLOCK_END\n"
        let other = config.replacingOccurrences(of: "Textured PEI", with: "Smooth")
            .replacingOccurrences(of: "; notes = private", with: "; sparse_infill_pattern = grid")
        let same = try layers(config + first, other + first)
        precondition(same.changed == 0)
        let summary = try GcodeComparison.compare(source: source, bytes: Int64((config + first).utf8.count),
                                                  reference: reference)
        precondition(summary.changedSettings == ["curr_bed_type", "sparse_infill_pattern"])
        precondition(summary.local.settings == ["curr_bed_type": "Textured PEI"])
    }

    private static func checkXY() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let local = root.appendingPathComponent("local.gcode")
        let desktop = root.appendingPathComponent("desktop.gcode")
        let prefix = """
        ; CONFIG_BLOCK_START
        ; printer_model = Bambu Lab A1
        ; gcode_flavor = marlin
        ; CONFIG_BLOCK_END
        G1 X-48
        ; Z_HEIGHT: 0.2
        ; printing object Cube.stl
        G1 X250 Y2
        """
        let suffix = "\n; stop printing object Cube.stl\n"
        try (prefix + "\nG1 X256 Y0" + suffix).write(to: desktop, atomically: true, encoding: .utf8)
        func scan(_ motion: String, startup: String = "G1 X-48") throws -> A1XYReview {
            let code = prefix.replacingOccurrences(of: "G1 X-48", with: startup) + "\n" + motion + suffix
            try code.write(to: local, atomically: true, encoding: .utf8)
            let report = try GcodeComparison.compare(source: local, bytes: Int64(code.utf8.count), reference: desktop)
            precondition(report.reference.xy.moves == 2 && report.reference.xy.findings.isEmpty)
            precondition(!report.reference.xy.incomplete)
            return report.local.xy
        }
        let area = "G29 A1 X116.05 Y116.05 I23.9 J23.9"
        let leveling = try scan("G1 X255", startup: "G29.2 S1\n" + area + "\nG29.1 Z-0.02")
        precondition(leveling.levelingArea == area && leveling.findings.isEmpty)
        for command in ["G29 A1 X250 Y116 I24 J24", "G29 A1 X1 Y2 I0 J3", area + "\n" + area] {
            let invalid = try scan("G1 X255", startup: command)
            precondition(invalid.findings.first?.issue == .leveling)
        }
        for command in ["G28", area] {
            let late = try scan(command)
            precondition(late.findings.first?.issue == .calibration)
        }
        let park = """
        ; SKIPPABLE_START
        M622 J1
        G1 X0 Y2
        G1 X-48.2
        G1 X0
        M623
        ; SKIPPABLE_END
        """
        let relative = try scan(park + "\nG91\nG1 X10")
        precondition(relative.scripts == 1 && relative.findings.map(\.issue) == [.parking, .unknown])
        let first = relative.findings[0]
        precondition(first.line == 12 && first.layer == 1 && first.z == 0.2)
        precondition(GcodeComparison.previewIndex(layer: first.layer, z: first.z, layerCount: 1,
                                                 markerCount: 1, height: { _ in 0.2 }) == 0)
        precondition(GcodeComparison.previewIndex(layer: first.layer, z: first.z, layerCount: 1,
                                                 markerCount: 1, height: { _ in 0.4 }) == nil)
        let anchored = try scan(park + "\nG1 X250\nG91\nG1 X6")
        precondition(anchored.findings.map(\.issue) == [.parking])
        let excursion = try scan(park + "\nG1 Y257\nG1 Y300")
        precondition(excursion.findings.map(\.issue) == [.parking, .outside])
        let safe = try scan("G1 X255 Y10\nG2 X255 Y20 I0 J5")
        precondition(safe.arcs == 1 && safe.findings.isEmpty)
        for (motion, issue) in [
            ("G1 X255 Y10\nG3 X255 Y20 I0 J5", A1XYReview.Issue.outside),
            ("G1 X255 Y10\nG2 I2", .outside),
            ("G2 X250 Y5 I0 J1", .unknown),
            ("G1 X1 X2", .unknown),
            ("G1 Xnan", .unknown),
            ("N1 g91\nN2 g1 x6.001", .outside),
            ("; SKIPPABLE_START\nM622 J1\nG91\nM623\n; SKIPPABLE_END", .mode),
            ("; SKIPPABLE_START\nM622 J1\n; SKIPPABLE_END", .structure),
            ("; SKIPPABLE_START\nM622 J1\nM622 J1\nG1 X0 Y2\nM623\nG91\nG1 X5\nG90\nM623\n; SKIPPABLE_END", .firmware)
        ] {
            let audit = try scan(motion)
            precondition(audit.findings.first?.issue == issue, "Unexpected XY result for \(motion)")
        }
        let scripted = try scan("""
        ; SKIPPABLE_START
        ; SKIPTYPE: timelapse
        M622 J1
        G1 X-48.2 F3000 ; move to safe pos
        G1 X0
        M623
        ; SKIPTYPE: head_wrap_detect
        M622 J1
        G0 X261 Y250 F20000
        G39 S1
        M623
        ; SKIPPABLE_END
        """)
        precondition(scripted.findings.map(\.script) == [.timelapse, .probe, .probe])
        precondition(scripted.findings.map(\.command) == ["G1 X-48.2 F3000", "G0 X261 Y250 F20000", "G39 S1"])
        precondition(Set(scripted.findings.map(\.id)).count == 3)
        let unresolved = try scan("G91\n; SKIPPABLE_START\nG90\n; SKIPPABLE_END\nG1 X10 Y10")
        precondition(unresolved.findings.map(\.issue) == [.mode, .unknown])
        let unfinished = try scan("; SKIPPABLE_START")
        precondition(unfinished.incomplete)
    }

    private static func checkProgress() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("local.gcode")
        let reference = root.appendingPathComponent("desktop.gcode")
        let sample = """
        ; CONFIG_BLOCK_START
        ; printer_model = Bambu Lab A1
        ; gcode_flavor = marlin
        ; disable_m73 = 0
        ; CONFIG_BLOCK_END
        M73 P0 R17
        M73.2 R1
        ; Z_HEIGHT: 0.2
        M73 L1
        N10 m73 r9 p50 ; M73 P0 R99
        ; Z_HEIGHT: 0.4
        M73 L2
        M73 P100 R0
        """
        try Data(sample.utf8).write(to: source)
        func read(_ text: String) throws -> GcodeComparison.Summary {
            try Data(text.utf8).write(to: reference)
            let report = try GcodeComparison.compare(source: source, bytes: Int64(sample.utf8.count), reference: reference)
            precondition(report.local.progress.review(layers: report.local.layers, disabled: false).isEmpty)
            return report.reference
        }
        let result = try read(sample)
        precondition(result.isA1 && result.layers == 2 && result.progress.notices == 2)
        precondition(result.progress.updates == 3 && result.progress.initialMinutes == 17)
        precondition(result.progress.percent == 100 && result.progress.minutes == 0)
        for (original, replacement, expected) in [
            ("M73 L1", "M73 L2", "Line 9"),
            ("M73 L2", "", "Layer notices"),
            ("M73 L2", "M73 L2\nM73 L2", "Line 13"),
            ("P0 R17", "P1 R17", "Line 6"),
            ("r9 p50", "r18 p50", "Line 10"),
            ("r9 p50", "r9 p50\nM73 P49 R8", "Line 11"),
            ("P100 R0", "P100 R1", "Line 13"),
            ("P100 R0", "P101 R0", "Line 13"),
            ("M73 P100 R0", "", "Missing final"),
            ("N10", "Nbad", "Line 10"),
            ("P0 R17", "P0 P0", "Line 6"),
            ("P0 R17", "P0 R-1", "Line 6"),
            ("M73 L1", "M73L1", "Line 9"),
            ("M73 L1", "M73 L9999999999", "Line 9")
        ] {
            let test = try read(sample.replacingOccurrences(of: original, with: replacement))
            let issues = test.progress.review(layers: test.layers, disabled: false)
            precondition(issues.contains { $0.contains(expected) }, "Missed M73 issue \(replacement)")
        }
        let disabled = try read(sample.replacingOccurrences(of: "disable_m73 = 0", with: "disable_m73 = 1"))
        precondition(disabled.settings["disable_m73"] == "1")
        precondition(disabled.progress.review(layers: 2, disabled: true).count == 1)
        let onlyLayers = try read("; Z_HEIGHT: 0.2\nM73 L1")
        precondition(onlyLayers.progress.review(layers: 1, disabled: true).isEmpty)
        precondition(!onlyLayers.progress.review(layers: 2, disabled: true).isEmpty)
    }

    private static func checkAcceleration() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("source.gcode")
        let reference = root.appendingPathComponent("comparison.gcode")
        let sample = """
        ; CONFIG_BLOCK_START
        ; printer_model = Bambu Lab A1
        ; gcode_flavor = marlin
        ; machine_max_acceleration_x = 12000,12000
        ; machine_max_acceleration_y = 12000,12000
        ; machine_max_acceleration_z = 1500,1500
        ; machine_max_acceleration_e = 5000,5000
        ; machine_max_acceleration_retracting = 5000,5000
        ; machine_max_acceleration_travel = 9000,9000
        ; machine_max_acceleration_extruding = 12000,12000
        ; CONFIG_BLOCK_END
        M201 X12000 Y12000 Z1500 E5000
        M204 P12000 R5000 T9000
        G28
        M201.2 K1.0
        N10 m204 s9000 ; M204 S15000
        G1 X20 Y20
        """
        try Data(sample.utf8).write(to: source)
        func compare(_ text: String) throws -> GcodeComparison {
            try Data(text.utf8).write(to: reference)
            return try GcodeComparison.compare(source: source, bytes: Int64(sample.utf8.count), reference: reference)
        }
        let old = sample.replacingOccurrences(of: "T9000", with: "T12000")
            .replacingOccurrences(of: "s9000", with: "s10000")
        let result = try compare(old)
        let local = result.local
        precondition(local.isA1 && local.acceleration.review(local.settings).isEmpty)
        precondition(local.acceleration.initial["X"]?.value == 12000)
        precondition(local.acceleration.initial["T"]?.line == 13)
        precondition(local.acceleration.peaks["S"]?.line == 16)
        let desktop = result.reference
        precondition(desktop.acceleration.review(desktop.settings).count == 2)
        precondition(desktop.acceleration.peaks["S"]?.value == 10000)
        let late = try compare(sample.replacingOccurrences(of: "M201 X", with: "G01 Z2\nM201 X")).reference
        precondition(late.acceleration.initial.isEmpty && late.acceleration.review(late.settings).count == 7)
        let changed = try compare(sample + "\nM204 T9200").reference
        precondition(changed.acceleration.initial["T"]?.value == 9000)
        precondition(changed.acceleration.review(changed.settings).count == 1)
        // A self-consistent modified profile must not mask over-limit commands.
        let raised = try compare(old.replacingOccurrences(of: "9000,9000", with: "12000,12000")).reference
        let issues = raised.acceleration.review(raised.settings)
        precondition(issues.contains { $0.hasPrefix("M204 T exceeds") })
        precondition(issues.contains { $0.hasPrefix("Shared M204 S exceeds") })
        let reduced = try compare(sample.replacingOccurrences(of: "9000,9000", with: "6000,6000")
            .replacingOccurrences(of: "T9000", with: "T6000")).reference
        precondition(reduced.acceleration.review(reduced.settings).contains { $0.hasPrefix("Shared M204 S exceeds") })
        let missing = try compare(old.replacingOccurrences(of: "machine_max_acceleration_travel", with: "unused")).reference
        precondition(missing.acceleration.review(missing.settings).contains { $0.hasPrefix("Shared M204 S exceeds") })
        for command in ["M201 E5001", "M201 Z1501", "M204 R5001"] {
            let bad = try compare(sample + "\n" + command).reference
            precondition(bad.acceleration.review(bad.settings).count == 1)
        }
        for command in ["M204 S-1", "M204 SNaN", "M204 T1 T2", "M204T1", "M201"] {
            let bad = try compare(sample + "\n" + command).reference
            precondition(bad.acceleration.invalidLine == 18)
        }
        let other = try compare(sample.replacingOccurrences(of: "Bambu Lab A1", with: "Other"))
        precondition(!other.reference.isA1)
        do {
            _ = try compare(sample.replacingOccurrences(of: "; CONFIG_BLOCK_END",
                with: "; machine_max_acceleration_x = 6000\n; CONFIG_BLOCK_END"))
            preconditionFailure("Accepted conflicting machine settings")
        } catch let failure as CocoaError { precondition(failure.code == .fileReadCorruptFile) }
    }

    private static func checkComparison() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("plate.gcode")
        let reference = root.appendingPathComponent("desktop.gcode")
        let sample = "; CONFIG_BLOCK_START\n; printer_settings_id = Test\n; CONFIG_BLOCK_END\n" +
            "; Z_HEIGHT: 0.2\nG1 X1 E1 ; note\nG1 X2 E2\n; filament used [mm] = 2"
        try Data(sample.utf8).write(to: source)
        func compare(_ text: String) throws -> GcodeComparison {
            try Data(text.utf8).write(to: reference)
            return try GcodeComparison.compare(source: source, bytes: Int64(sample.utf8.count), reference: reference)
        }
        let match = try compare(";" + String(repeating: "a", count: 65534) + "\r\n; Z_HEIGHT: 0.20\r\n G1 X1 E1\r\nG1 X2 E2")
        precondition(match.firstCommand == nil && match.firstHeight == nil)
        precondition(match.local.machine == "Test" && match.local.material == "2")
        precondition(match.reference.commands == 2 && match.reference.lines == 4)
        let changed = try compare("; Z_HEIGHT: 0.3\nG1 X1 E1\nG1 X2 E3")
        precondition(changed.firstCommand?.ordinal == 2 && changed.firstHeight?.ordinal == 1)
        precondition(changed.firstCommand?.local.contains("Line 6") == true)
        let short = try compare("G1 X1 E1")
        precondition(short.firstCommand?.reference.contains("End of file") == true)
        let long = try compare(sample + "\nG1 X3 E3\nG1 X4")
        precondition(long.firstCommand?.ordinal == 3 && long.reference.commands == 4)
        for bad in ["", "; comment", "G1\0X", "G1\n; CONFIG_BLOCK_START", "; Z_HEIGHT: nan\nG1",
                    String(repeating: "x", count: 1_048_577)] {
            do {
                _ = try compare(bad)
                preconditionFailure("Accepted invalid reference")
            } catch let failure as CocoaError { precondition(failure.code == .fileReadCorruptFile) }
        }
    }

    private static func verifyCopy(source: URL, bytes: Int64, payload: Data) throws -> URL {
        let copy = try GcodeCopy.prepare(source: source, name: "Plate 1", bytes: bytes)
        precondition(copy.url.lastPathComponent == "Plate 1.gcode" && copy.url != source)
        let identical = try GcodeCopy.identical(source, copy.url, bytes: bytes)
        precondition(identical)
        let saved = source.appendingPathExtension("gcode")
        defer { try? FileManager.default.removeItem(at: saved) }
        let missing = try copy.checkSaved(saved)
        let internalCopy = try copy.checkSaved(copy.url)
        precondition(missing == .unreadable && internalCopy == .unreadable)
        let link = saved.appendingPathExtension("alias")
        try FileManager.default.linkItem(at: copy.url, to: link)
        defer { try? FileManager.default.removeItem(at: link) }
        let aliasResult = try copy.checkSaved(link)
        precondition(aliasResult == .unreadable)
        try payload.write(to: saved)
        let verified = try copy.checkSaved(saved)
        precondition(verified == .match)
        var changed = payload
        changed[changed.count - 1] = 66
        try changed.write(to: saved)
        let edited = try copy.checkSaved(saved)
        precondition(edited == .differentContents)
        try changed.dropLast().write(to: saved)
        let shorter = try copy.checkSaved(saved)
        precondition(shorter == .differentSize(bytes - 1))
        try changed.write(to: copy.url)
        let corrupted = try GcodeCopy.identical(source, copy.url, bytes: bytes)
        precondition(!corrupted)
        try changed.dropLast().write(to: copy.url)
        let truncated = try GcodeCopy.identical(source, copy.url, bytes: bytes)
        precondition(!truncated)
        return copy.url.deletingLastPathComponent()
    }
}
