// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca integration, 2026-12-26. See ../AUTHORS.md.

import Foundation

/// ABI 45 copies the processor's msg to code and error_code to message.
/// OrcaSlicer 2.5.4 checks plate readiness separately from the 1000C001
/// enclosure warning (MainFrame::can_export_gcode, PartPlate.hpp:675).
/// This classification is only for local files. Keep the engine report intact.
enum LocalExportWarning: Equatable {
    case advisory, bedTemperature, traditionalTimelapse(String), blocking

    init(critical: Bool, gcode: Bool, code: String, message: String, detail: String = "") {
        if gcode && code == "bed_temperature_too_high_than_filament" && message == "1000C001" {
            self = .bedTemperature
        } else if let id = TimelapseReview.identifier(critical: critical, gcode: gcode, code: code,
                                                      message: message, detail: detail) {
            self = .traditionalTimelapse(id)
        } else {
            self = critical ? .blocking : .advisory
        }
    }
}

// OrcaSlicer 2.5.4 emits a second code for older A-series firmware.
// GCodeProcessor.cpp:8505 and SelectMachine.cpp:2872 treat this as one
// surface-quality warning. Keep both ABI records and the original plate report.
enum TimelapseReview {
    static let keys: Set<String> = ["timelapse_type", "enable_prime_tower", "wipe_tower_no_sparse_layers"]
    static let codes: Set<String> = ["10018003", "1000C003"]

    static func identifier(critical: Bool, gcode: Bool, code: String, message: String, detail: String) -> String? {
        guard critical, gcode, code == "not_support_traditional_timelapse", detail.isEmpty,
              codes.contains(message) else { return nil }
        return message
    }

    static func complete(_ identifiers: [String]) -> Bool {
        identifiers.count == codes.count && Set(identifiers) == codes
    }

    // Desktop Tab.cpp requires a full-height prime tower for Smooth.
    // These are instructions only. The existing editor owns all changes.
    static func guidance(_ values: [String: String]) -> String {
        guard let mode = values["timelapse_type"], ["0", "1"].contains(mode),
              let tower = values["enable_prime_tower"], ["0", "1"].contains(tower),
              let sparse = values["wipe_tower_no_sparse_layers"], ["0", "1"].contains(sparse) else {
            return "Check the active process in Prepare. Some timelapse settings are unavailable."
        }
        if mode == "0" {
            return "Traditional timelapse can leave marks on thin walls. To try Smooth, allow space and material for a prime tower on every layer."
        }
        if tower == "0" && sparse == "1" {
            return "Smooth needs a prime tower on every layer. Enable the prime tower and turn off No sparse layers."
        }
        if tower == "0" { return "Enable the prime tower for Smooth timelapse." }
        if sparse == "1" { return "Turn off No sparse layers so the prime tower reaches every layer." }
        return "Check the prime tower position in Prepare. Slice the plate again and review all warnings."
    }
}

/// A device-local display choice. Keep the original result for export checks,
/// diagnostics and archived reports, even when every visible warning is hidden.
enum BedWarningDisplay {
    static let key = "slice.hideBedWarning1000C001"

    static func shows(_ warning: LocalExportWarning, hidden: Bool) -> Bool {
        !hidden || warning != .bedTemperature
    }

    static func statusNote(_ warnings: [LocalExportWarning], defaults: UserDefaults = .standard) -> String {
        let hidden = defaults.bool(forKey: key)
        let count = warnings.filter { shows($0, hidden: hidden) }.count
        return count == 0 ? "" : " · \(count) warning(s)"
    }
}

enum GcodeFormat: String, Sendable {
    case plain = ".gcode"
    case sliced3mf = ".gcode.3mf"
}

/// Only a single, current plate may leave the private preview directory.
/// Check the original warning list before any filtering for display.
struct GcodeExport: Identifiable {
    let id: UInt64
    let url: URL
    let format: GcodeFormat

    static func timelapseIDs(_ warnings: [LocalExportWarning]) -> [String] {
        warnings.compactMap {
            if case let .traditionalTimelapse(id) = $0 { return id }
            return nil
        }
    }

    static func blocksLocalFile(_ warnings: [LocalExportWarning]) -> Bool {
        if warnings.contains(.blocking) { return true }
        let ids = timelapseIDs(warnings)
        return !ids.isEmpty && !TimelapseReview.complete(ids)
    }

    static func reviewed(_ warnings: [LocalExportWarning], acknowledged: Bool) -> Bool {
        !blocksLocalFile(warnings) && (timelapseIDs(warnings).isEmpty || acknowledged)
    }

    static func blocker(current: Bool, singlePlate: Bool, warnings: [LocalExportWarning], bytes: Int64) -> String? {
        if blocksLocalFile(warnings) { return "Export blocked by critical slicing warnings." }
        if !singlePlate { return "Slice one plate to export G-code." }
        if !current || bytes <= 0 { return "Slice the current plate again to export G-code." }
        return nil
    }

    /// One visible path component with one G-code extension.
    static func filename(_ input: String, format: GcodeFormat = .plain) -> String? {
        var base = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = format.rawValue
        for ext in [GcodeFormat.sliced3mf.rawValue, GcodeFormat.plain.rawValue] {
            if base.lowercased().hasSuffix(ext) { base.removeLast(ext.count); break }
        }
        base = base.trimmingCharacters(in: .whitespaces)
        let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:"))
        guard !base.isEmpty, !base.hasPrefix("."), !base.hasSuffix("."),
              !base.lowercased().hasSuffix(".gcode"), base.rangeOfCharacter(from: forbidden) == nil,
              !base.lowercased().hasSuffix(".3mf"),
              base.utf8.count + suffix.utf8.count <= 255 else { return nil }
        return base + suffix
    }

    static func matchesReport(_ url: URL, bytes: Int64) -> Bool {
        guard bytes > 0, url.isFileURL,
              let info = try? FileManager.default.attributesOfItem(atPath: url.path),
              info[.type] as? FileAttributeType == .typeRegular,
              let size = info[.size] as? NSNumber else { return false }
        return size.int64Value == bytes
    }
}

/// Keep the private copy alive until the Files picker releases it.
final class GcodeCopy: Identifiable, Sendable {
    let url: URL
    private let folder: URL

    let bytes: Int64

    private init(url: URL, folder: URL, bytes: Int64) {
        self.bytes = bytes
        self.url = url
        self.folder = folder
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    static func prepare(source: URL, name: String, bytes: Int64) throws -> GcodeCopy {
        let files = FileManager.default
        guard let filename = GcodeExport.filename(name),
              GcodeExport.matchesReport(source, bytes: bytes) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        let url = folder.appendingPathComponent(filename, isDirectory: false)
        let copy = GcodeCopy(url: url, folder: folder, bytes: bytes)
        try files.copyItem(at: source, to: url)
        guard try identical(source, url, bytes: bytes) else { throw CocoaError(.fileReadCorruptFile) }
        return copy
    }

    /// Keep a private archive snapshot for the picker and saved-file readback.
    static func package(name: String, write: (URL) throws -> Int64) throws -> GcodeCopy {
        guard let filename = GcodeExport.filename(name, format: .sliced3mf) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let files = FileManager.default
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        do {
            let staging = folder.appendingPathComponent("plate.gcode.3mf")
            let bytes = try write(staging)
            guard GcodeExport.matchesReport(staging, bytes: bytes) else { throw CocoaError(.fileReadCorruptFile) }
            let url = folder.appendingPathComponent(filename)
            if url != staging { try files.moveItem(at: staging, to: url) }
            return GcodeCopy(url: url, folder: folder, bytes: bytes)
        } catch {
            try? files.removeItem(at: folder)
            throw error
        }
    }

    enum Readback: Equatable, Sendable {
        case match
        case differentSize(Int64)
        case differentContents
        case unreadable
    }

    /// Compare against the exact copy handed to Files, even if the engine output path is reused.
    func checkSaved(_ selected: URL) throws -> Readback {
        guard selected.isFileURL, selected.standardizedFileURL != url.standardizedFileURL,
              let info = try? FileManager.default.attributesOfItem(atPath: selected.path),
              info[.type] as? FileAttributeType == .typeRegular,
              let length = info[.size] as? NSNumber,
              GcodeExport.matchesReport(url, bytes: bytes) else { return .unreadable }
        // A provider can give the same file a second path. An alias of the
        // private snapshot is not independent proof of a saved copy.
        if let source = try? FileManager.default.attributesOfItem(atPath: url.path),
           let device = info[.systemNumber] as? NSNumber, let inode = info[.systemFileNumber] as? NSNumber,
           device == source[.systemNumber] as? NSNumber, inode == source[.systemFileNumber] as? NSNumber {
            return .unreadable
        }
        guard length.int64Value == bytes else { return .differentSize(length.int64Value) }
        guard try Self.identical(url, selected, bytes: bytes) else { return .differentContents }
        let after = try FileManager.default.attributesOfItem(atPath: selected.path)
        guard info[.modificationDate] as? Date == after[.modificationDate] as? Date,
              info[.systemNumber] as? NSNumber == after[.systemNumber] as? NSNumber,
              info[.systemFileNumber] as? NSNumber == after[.systemFileNumber] as? NSNumber else {
            return .unreadable
        }
        return .match
    }

    /// Bound memory independently of the size of the sliced plate.
    static func identical(_ source: URL, _ copy: URL, bytes: Int64) throws -> Bool {
        guard GcodeExport.matchesReport(source, bytes: bytes),
              GcodeExport.matchesReport(copy, bytes: bytes) else { return false }
        let original = try FileHandle(forReadingFrom: source)
        defer { try? original.close() }
        let duplicate = try FileHandle(forReadingFrom: copy)
        defer { try? duplicate.close() }
        var remaining = bytes
        while remaining > 0 {
            try Task.checkCancellation()
            let count = Int(min(remaining, 65536))
            guard let block = try original.read(upToCount: count), !block.isEmpty,
                  let other = try duplicate.read(upToCount: block.count), block == other else { return false }
            remaining -= Int64(block.count)
        }
        return GcodeExport.matchesReport(source, bytes: bytes) && GcodeExport.matchesReport(copy, bytes: bytes)
    }
}

/// Numeric evidence from the A1 legacy Marlin output. Never authorizes export.
struct A1AccelerationReview: Sendable {
    struct Reading: Sendable {
        let value: Double
        let line: Int

        var label: String { String(format: "%g", value) + " · Line \(line)" }
    }

    private(set) var initial: [String: Reading] = [:]
    private(set) var peaks: [String: Reading] = [:]
    private(set) var invalidLine: Int?
    private(set) var moving = false

    // OrcaSlicer 2.5.4 BBL normal mode, including inherited A1 machine limits.
    // The exported profile itself can be modified or reduced by the CLI.
    static let axes = ["X", "Y", "Z", "E", "P", "R", "T"]
    static let catalog: [String: Double] = ["X": 12000, "Y": 12000, "Z": 1500, "E": 5000,
                                            "P": 12000, "R": 5000, "T": 9000]
    static let keys = ["X": "machine_max_acceleration_x", "Y": "machine_max_acceleration_y",
                       "Z": "machine_max_acceleration_z", "E": "machine_max_acceleration_e",
                       "R": "machine_max_acceleration_retracting",
                       "T": "machine_max_acceleration_travel", "P": "machine_max_acceleration_extruding"]

    static func command(_ axis: String) -> String {
        ("XYZE".contains(axis) ? "M201 " : "M204 ") + axis
    }

    static func declared(_ key: String, in settings: [String: String]) -> Double? {
        guard let field = keys[key], let text = settings[field]?.split(separator: ",", omittingEmptySubsequences: false).first,
              let value = Double(text.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))),
              value.isFinite, value > 0 else { return nil }
        return value
    }

    func review(_ settings: [String: String]) -> [String] {
        var issues = [String]()
        if let invalidLine { issues.append("Unreadable acceleration command on line \(invalidLine).") }
        for axis in Self.axes {
            let code = Self.command(axis)
            let limit = Self.declared(axis, in: settings)
            guard let stock = Self.catalog[axis] else { continue }
            if let limit, limit != stock {
                issues.append("\(code) profile differs from the stock A1 value of \(Int(stock)) mm/s².")
            }
            if limit == nil || initial[axis] == nil {
                issues.append("\(code) is missing a profile or startup value.")
            }
            if let peak = peaks[axis], peak.value > min(stock, limit ?? stock) {
                issues.append("\(code) exceeds the A1 or profile limit on line \(peak.line).")
            } else if let start = initial[axis], let limit, start.value != limit {
                issues.append("\(code) differs from its profile on line \(start.line).")
            }
        }
        // Marlin S applies to both travel and extrusion, even if a declaration is missing.
        let shared = ["T", "P"].flatMap { axis in
            [Self.catalog[axis], Self.declared(axis, in: settings)].compactMap { $0 }
        }.min()
        if let s = peaks["S"], let shared, s.value > shared {
            issues.append("Shared M204 S exceeds the print or travel limit on line \(s.line).")
        }
        return issues
    }

    mutating func observe(_ op: String, args: ArraySlice<Substring>, line: Int) {
        if !moving, ["G0", "G1", "G2", "G3", "G00", "G01", "G02", "G03", "G28"].contains(op) {
            moving = true
            return
        }
        guard op != "M201.2", op.hasPrefix("M201") || op.hasPrefix("M204") else { return }
        guard (op == "M201" || op == "M204"), !args.isEmpty else {
            invalidLine = invalidLine ?? line
            return
        }
        let allowed = op == "M201" ? "XYZE" : "PRTS"
        var seen = Set<String>()
        for arg in args {
            let axis = arg.prefix(1).uppercased()
            let digits = arg.dropFirst()
            guard allowed.contains(axis), seen.insert(axis).inserted,
                  digits.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == "+") }),
                  let value = Double(digits), value.isFinite, value > 0 else {
                invalidLine = invalidLine ?? line
                return
            }
            let reading = Reading(value: value, line: line)
            if !moving { initial[axis] = reading }
            if value > (peaks[axis]?.value ?? 0) { peaks[axis] = reading }
        }
    }
}

/// Normal-mode M73 output from OrcaSlicer 2.5.4 and one-based A1 layer notices.
/// Keep only counts, endpoints and the first line of each error kind.
struct A1ProgressReview: Sendable {
    private(set) var updates = 0
    private(set) var notices = 0
    private(set) var initialMinutes: Int?
    private(set) var percent: Int?
    private(set) var minutes: Int?
    private var errors: [String: Int] = [:]

    private mutating func flag(_ message: String, _ line: Int) {
        if errors[message] == nil { errors[message] = line }
    }

    mutating func observe(_ op: String, args: ArraySlice<Substring>, line: Int, layer: Int, validPrefix: Bool) {
        guard op != "M73.2" else { return }
        guard validPrefix, op == "M73", (1...2).contains(args.count) else {
            return flag("Unreadable M73", line)
        }
        var fields = [String: Int]()
        for arg in args {
            let key = arg.prefix(1).uppercased()
            let value = arg.dropFirst()
            guard ["P", "R", "L"].contains(key), fields[key] == nil,
                  (1...9).contains(value.utf8.count), value.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let number = Int(value) else { return flag("Unreadable M73", line) }
            fields[key] = number
        }
        if fields.count == 1, let index = fields["L"] {
            notices += 1
            if index != layer || layer != notices { flag("M73 layer sequence differs", line) }
            return
        }
        guard let p = fields["P"], let r = fields["R"] else { return flag("Unreadable M73", line) }
        if let previous = percent, let remaining = minutes {
            if p < previous || r > remaining { flag("Progress moved backwards", line) }
        } else {
            initialMinutes = r
            if p != 0 { flag("Progress did not start at 0%", line) }
        }
        if p > 100 || (p == 100 && r != 0) { flag("Invalid progress or remaining time", line) }
        percent = p
        minutes = r
        updates += 1
    }

    func review(layers: Int, disabled: Bool) -> [String] {
        var issues = errors.map { "\($0.key) · Line \($0.value)" }.sorted()
        if disabled {
            if updates > 0 { issues.append("Progress updates present despite disable_m73.") }
        } else if percent != 100 || minutes != 0 {
            issues.append("Missing final M73 P100 R0.")
        }
        if notices != layers && (!disabled || notices > 0) {
            issues.append("Layer notices differ from the number of layer markers.")
        }
        return issues
    }
}

/// Mirrors a1_limits.py ObjectXY for the streaming desktop comparison.
/// Only inspect the A1 centerline. Never infer which firmware path was taken.
struct A1XYReview: Sendable {
    enum Issue: String, Sendable {
        case outside = "Object path outside 0–256 mm"
        case unknown = "Object path needs review"
        case parking = "Conditional path outside 0–256 mm"
        case firmware = "Conditional path needs review"
        case structure = "Unbalanced object or firmware markers"
        case mode = "Coordinate mode depends on firmware"
        case leveling = "Invalid or repeated A1 bed leveling area"
        case calibration = "Unexpected homing or bed leveling after layer start"
    }
    // Fixed labels bound the report size even for arbitrary imported comments.
    enum Script: String, Sendable {
        case timelapse = "Timelapse"
        case probe = "Head wrap detection"
        case other = "Other conditional motion"
    }
    struct Finding: Identifiable, Sendable {
        let script: Script?
        let command: String?
        let issue: Issue
        let line: Int
        let layer: Int
        let z: Double?
        var id: String { (script?.rawValue ?? "") + issue.rawValue }
    }
    private struct Position: Sendable {
        var x: Double?
        var y: Double?
        var absolute: Bool? = true
        var mm: Bool? = true
        var xyPlane: Bool? = true
        var relativeCenter: Bool? = true
        mutating func forget() { x = nil; y = nil }
    }

    private var position = Position()
    private var entry: Position?
    private var script: Script?
    private var branches: [Position] = []
    private var object = false
    private var sawObject = false
    private(set) var moves = 0
    private(set) var arcs = 0
    private(set) var scripts = 0
    private(set) var findings: [Finding] = []
    private(set) var levelingArea: String?

    private static func validLevelArea(_ args: ArraySlice<Substring>) -> Bool {
        guard args.count == 5, args.first == "A1" else { return false }
        var values: [Double] = []
        for (axis, word) in zip("XYIJ", args.dropFirst()) {
            let digits = word.dropFirst()
            guard word.first == axis,
                  digits.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
                  let value = Double(digits), value.isFinite else { return false }
            values.append(value)
        }
        return values[2] > 0 && values[3] > 0 &&
            values[0] + values[2] <= 256 && values[1] + values[3] <= 256
    }
    var incomplete: Bool { !sawObject || object || entry != nil || moves == 0 }

    private mutating func flag(_ issue: Issue, _ line: Int, _ layer: Int, _ z: Double?, command: String? = nil) {
        guard !findings.contains(where: { $0.issue == issue && $0.script == script }) else { return }
        let excerpt = command.map { String($0.prefix(96)) }
        findings.append(Finding(script: script, command: excerpt, issue: issue, line: line, layer: layer, z: z))
    }

    private mutating func merge(_ skipped: Position, _ line: Int, _ layer: Int, _ z: Double?) {
        if position.x != skipped.x { position.x = nil }
        if position.y != skipped.y { position.y = nil }
        var changed = false
        if position.absolute != skipped.absolute { position.absolute = nil; changed = true }
        if position.mm != skipped.mm { position.mm = nil; changed = true }
        if position.xyPlane != skipped.xyPlane { position.xyPlane = nil; changed = true }
        if position.relativeCenter != skipped.relativeCenter { position.relativeCenter = nil; changed = true }
        if changed {
            position.forget()
            flag(.mode, line, layer, z)
        }
    }

    mutating func marker(_ text: String, line: Int, layer: Int, z: Double?) {
        if text == "; SKIPPABLE_START" {
            if entry != nil { flag(.structure, line, layer, z) }
            entry = position
            script = .other
            scripts += 1
            if position.absolute != true || position.mm != true { flag(.mode, line, layer, z) }
        } else if entry != nil && text.hasPrefix("; SKIPTYPE:") {
            switch text {
            case "; SKIPTYPE: timelapse": script = .timelapse
            case "; SKIPTYPE: head_wrap_detect": script = .probe
            default: script = .other
            }
        } else if text == "; SKIPPABLE_END" {
            if !branches.isEmpty || entry == nil {
                flag(.structure, line, layer, z)
                position.forget()
                branches.removeAll()
            }
            if let entry { merge(entry, line, layer, z) }
            entry = nil
            script = nil
        } else {
            let start = text.hasPrefix("; printing object ")
            guard start || text.hasPrefix("; stop printing object ") else { return }
            if start == object { flag(.structure, line, layer, z) }
            object = start
            if start { sawObject = true }
        }
    }

    mutating func observe(_ op: String, args: ArraySlice<Substring>, command: String, line: Int, layer: Int, z: Double?) {
        if entry != nil && (op == "M622" || op == "M623") {
            if op == "M622", branches.count < 16 {
                branches.append(position)
            } else if op == "M623", let skipped = branches.popLast() {
                merge(skipped, line, layer, z)
            } else {
                flag(.structure, line, layer, z)
                position.forget()
            }
            return
        }
        guard op.first == "G" else { return }
        if layer > 0 && (op == "G28" || op == "G29") {
            flag(.calibration, line, layer, z, command: command)
        } else if op == "G29" {
            if levelingArea == nil && Self.validLevelArea(args) {
                levelingArea = String(command.prefix(96))
            } else {
                flag(.leveling, line, layer, z, command: command)
            }
        }
        switch op {
        case "G90", "G91": position.absolute = op == "G90"
        case "G90.1", "G91.1": position.relativeCenter = op == "G91.1"
        case "G17", "G18", "G19": position.xyPlane = op == "G17"
        case "G20", "G21": position.mm = op == "G21"
        default:
            guard layer > 0 else { position.forget(); return }
            do {
                try move(op, args)
            } catch MotionError.outside {
                flag(entry == nil ? .outside : .parking, line, layer, z, command: command)
            } catch {
                position.forget()
                if object || entry != nil { flag(entry == nil ? .unknown : .firmware, line, layer, z, command: command) }
            }
        }
    }

    private enum MotionError: Error { case outside, unknown }
    private static func check(_ x: Double?, _ y: Double?) throws {
        if let x, !(0...256).contains(x) { throw MotionError.outside }
        if let y, !(0...256).contains(y) { throw MotionError.outside }
    }

    private mutating func move(_ op: String, _ args: ArraySlice<Substring>) throws {
        let arc = op == "G2" || op == "G3"
        guard position.mm == true, arc || op == "G0" || op == "G1" || op == "G92"
        else { throw MotionError.unknown }
        var axes: [Character: Double] = [:]
        for field in args {
            guard field.utf8.count <= 64, let axis = field.uppercased().first,
                  "XYZEFIJP".contains(axis), axes[axis] == nil,
                  field.dropFirst().utf8.allSatisfy({ (48...57).contains($0) || $0 == 46 || $0 == 43 || $0 == 45 }),
                  let value = Double(field.dropFirst()), value.isFinite else { throw MotionError.unknown }
            axes[axis] = value
        }
        if op == "G92" {
            guard !axes.isEmpty, axes["X"] == nil, axes["Y"] == nil else { throw MotionError.unknown }
            return
        }
        guard arc || axes["X"] != nil || axes["Y"] != nil else { return }
        let start = position
        guard let absolute = start.absolute else { throw MotionError.unknown }
        if let x = axes["X"] { position.x = absolute ? x : start.x.map { $0 + x } }
        if let y = axes["Y"] { position.y = absolute ? y : start.y.map { $0 + y } }
        guard object || entry != nil else { return }
        try Self.check(position.x, position.y)
        guard let x = position.x, let y = position.y else { throw MotionError.unknown }
        if start.x == nil || start.y == nil {
            guard !arc, axes["E"] == nil else { throw MotionError.unknown }
        } else {
            try Self.check(start.x, start.y)
        }
        if arc {
            guard let sx = start.x, let sy = start.y, start.xyPlane == true, start.relativeCenter == true,
                  (axes["P"] ?? 1) == 1 else { throw MotionError.unknown }
            try Self.checkArc(sx, sy, x, y, i: axes["I"] ?? 0, j: axes["J"] ?? 0, clockwise: op == "G2")
            arcs += 1
        }
        moves += 1
    }

    private static func checkArc(_ sx: Double, _ sy: Double, _ x: Double, _ y: Double,
                                 i: Double, j: Double, clockwise: Bool) throws {
        let cx = sx + i, cy = sy + j
        let r = hypot(sx - cx, sy - cy), other = hypot(x - cx, y - cy)
        guard r.isFinite, r > 0, abs(r - other) <= 0.01 else { throw MotionError.unknown }
        let start = atan2(sy - cy, sx - cx)
        let turn = 2 * Double.pi
        func distance(_ angle: Double) -> Double {
            let delta = (clockwise ? start - angle : angle - start).truncatingRemainder(dividingBy: turn)
            return delta < 0 ? delta + turn : delta
        }
        let sweep = sx == x && sy == y ? turn : distance(atan2(y - cy, x - cx))
        guard sweep > 0 else { throw MotionError.unknown }
        let radius = max(r, other)
        // Only cardinal extrema on the actual sweep can exceed both endpoints.
        for (index, offset) in [(radius, 0.0), (0.0, radius), (-radius, 0.0), (0.0, -radius)].enumerated()
            where distance(Double(index) * .pi / 2) <= sweep {
            try check(cx + offset.0, cy + offset.1)
        }
    }
}

/// Read two exports in lockstep. Never load a plate or a command list into memory.
/// Use the same OrcaSlicer markers as the offline benchmark checks.
struct GcodeComparison: Sendable {
    struct Summary: Sendable {
        var lines = 0
        var commands = 0
        var layers = 0
        var height: Double?
        var material: String?
        var machine: String?
        var process: String?
        var filament: String?
        var settings: [String: String] = [:]
        var acceleration = A1AccelerationReview()
        var progress = A1ProgressReview()
        var xy = A1XYReview()

        mutating func observe(_ command: String) {
            // Skip motion parsing on printers without an A1 review.
            switch command.first {
            case "M", "m", "N", "n": break
            case "G", "g": if acceleration.moving && !isA1 { return }
            default: return
            }
            let words = command.split(maxSplits: 10, whereSeparator: \.isWhitespace)
            guard let head = words.first else { return }
            let numbered = head.first == "N" || head.first == "n"
            let index = numbered ? 1 : 0
            guard words.indices.contains(index) else { return }
            let op = words[index].uppercased()
            let args = words.dropFirst(index + 1)
            if isA1 { xy.observe(op, args: args, command: command, line: lines, layer: layers, z: height) }
            if op.hasPrefix("M73") {
                let validPrefix = !numbered || (head.count > 1 && head.dropFirst().allSatisfy { $0.isASCII && $0.isNumber })
                progress.observe(op, args: args, line: lines, layer: layers, validPrefix: validPrefix)
            } else {
                acceleration.observe(op, args: args, line: lines)
            }
        }

        var isA1: Bool {
            settings["printer_model"] == "Bambu Lab A1" && settings["gcode_flavor"] == "marlin"
        }
    }

    struct Difference: Sendable {
        let ordinal: Int
        let local: String
        let reference: String
    }

    let local: Summary
    let reference: Summary
    let firstCommand: Difference?
    let firstHeight: Difference?

    var changedSettings: [String] {
        Set(local.settings.keys).union(reference.settings.keys)
            .filter { local.settings[$0] != reference.settings[$0] }.sorted()
    }

    struct LayerDifference: Identifiable, Sendable {
        let id: Int
        let leftZ: Double?
        let rightZ: Double?
        let leftCount: Int
        let rightCount: Int
        let first: Difference?
    }

    struct LayerReport: Sendable {
        var changed = 0
        var heightDifferences = 0
        var firstHeightDifference: Int?
        var rows: [LayerDifference] = []
    }

    /// Keep a single command per file. Re-align at each OrcaSlicer Z marker so
    /// an extra purge command does not mark every subsequent layer different.
    static func compareLayers(source: URL, bytes: Int64, reference: URL) throws -> LayerReport {
        guard GcodeExport.matchesReport(source, bytes: bytes) else { throw CocoaError(.fileReadCorruptFile) }
        let a = try Reader(source)
        let b = try Reader(reference)
        var report = LayerReport()
        var left = try a.next(stopAtMarker: true)
        var right = try b.next(stopAtMarker: true)
        var number = 0
        while true {
            try Task.checkCancellation()
            let leftZ = number == 0 || left == nil ? nil : a.summary.height
            let rightZ = number == 0 || right == nil ? nil : b.summary.height
            if number > 0 {
                if left != nil { left = try a.next(stopAtMarker: true) }
                if right != nil { right = try b.next(stopAtMarker: true) }
            }
            var leftCount = 0, rightCount = 0
            var first: Difference?
            while left?.isEmpty == false || right?.isEmpty == false {
                let hasLeft = left?.isEmpty == false
                let hasRight = right?.isEmpty == false
                if first == nil && left != right {
                    first = Difference(ordinal: max(leftCount, rightCount) + 1,
                        local: hasLeft ? a.location(left) : "End of section",
                        reference: hasRight ? b.location(right) : "End of section")
                }
                if hasLeft { leftCount += 1; left = try a.next(stopAtMarker: true) }
                if hasRight { rightCount += 1; right = try b.next(stopAtMarker: true) }
            }
            // Progress commands can shift marker positions without changing print Z.
            if leftZ != rightZ {
                report.heightDifferences += 1
                if report.firstHeightDifference == nil { report.firstHeightDifference = number }
            }
            if first != nil || leftZ != rightZ {
                report.changed += 1
                if report.rows.count < 100 {
                    report.rows.append(LayerDifference(id: number, leftZ: leftZ, rightZ: rightZ,
                        leftCount: leftCount, rightCount: rightCount, first: first))
                }
            }
            if left == nil && right == nil { break }
            number += 1
        }
        guard GcodeExport.matchesReport(source, bytes: bytes) else { throw CocoaError(.fileReadCorruptFile) }
        return report
    }

    /// An exact ordinal and Z match is required before navigating. Sequential
    /// objects may repeat the same height several times.
    static func previewIndex(_ row: LayerDifference, layerCount: Int, markerCount: Int,
                             height: (Int) -> Float?) -> Int? {
        previewIndex(layer: row.id, z: row.leftZ, layerCount: layerCount, markerCount: markerCount, height: height)
    }

    static func previewIndex(layer: Int, z: Double?, layerCount: Int, markerCount: Int,
                             height: (Int) -> Float?) -> Int? {
        guard layer > 0, layer <= layerCount, markerCount == layerCount,
              let z, let actual = height(layer - 1),
              abs(Double(actual) - z) < 0.0005 else { return nil }
        return layer - 1
    }

    private final class Reader {
        let file: FileHandle
        var summary = Summary()
        private var block = Data()
        private var offset = 0
        private var config = false
        private var finished = false

        init(_ url: URL) throws {
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            guard url.isFileURL, attributes[.type] as? FileAttributeType == .typeRegular else {
                throw CocoaError(.fileReadUnsupportedScheme)
            }
            file = try FileHandle(forReadingFrom: url)
        }

        deinit { try? file.close() }

        func line() throws -> String? {
            var bytes = Data()
            while true {
                if offset == block.endIndex {
                    try Task.checkCancellation()
                    block = try file.read(upToCount: 65536) ?? Data()
                    offset = block.startIndex
                    if block.isEmpty {
                        if bytes.isEmpty { return nil }
                        break
                    }
                }
                let end = block[offset...].firstIndex(of: 10) ?? block.endIndex
                guard bytes.count + (end - offset) <= 1_048_576 else { throw CocoaError(.fileReadCorruptFile) }
                bytes.append(contentsOf: block[offset..<end])
                offset = end
                if end < block.endIndex { offset += 1; break }
            }
            if bytes.last == 13 { bytes.removeLast() }
            guard !bytes.contains(0), !bytes.contains(13), let value = String(data: bytes, encoding: .utf8) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            summary.lines += 1
            return value.trimmingCharacters(in: .whitespaces)
        }

        static let reviewSettings: Set<String> = Set([
            "printer_settings_id", "filament_settings_id", "print_settings_id", "nozzle_diameter",
            "curr_bed_type", "filament_type", "filament_colour", "layer_height", "initial_layer_print_height",
            "sparse_infill_density", "sparse_infill_pattern", "enable_support", "brim_type", "wall_loops",
            "nozzle_temperature", "nozzle_temperature_initial_layer", "temperature_vitrification",
            "textured_plate_temp", "textured_plate_temp_initial_layer", "gcode_flavor", "printer_model", "disable_m73"
        ]).union(A1AccelerationReview.keys.values)

        func next(stopAtMarker: Bool = false) throws -> String? {
            if finished { return nil }
            while let row = try line() {
                if row.isEmpty { continue }
                if row.first != ";" {
                    let command = row.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces)
                    summary.commands += 1
                    if !stopAtMarker {
                        summary.observe(command)
                    }
                    return command
                }
                if row == "; CONFIG_BLOCK_START" {
                    guard !config else { throw CocoaError(.fileReadCorruptFile) }
                    config = true
                } else if row == "; CONFIG_BLOCK_END" {
                    guard config else { throw CocoaError(.fileReadCorruptFile) }
                    config = false
                } else if config {
                    if !stopAtMarker, let divider = row.firstIndex(of: "=") {
                        let key = row[..<divider].dropFirst().trimmingCharacters(in: .whitespaces)
                        if Self.reviewSettings.contains(key) {
                            let raw = row[row.index(after: divider)...].trimmingCharacters(in: .whitespaces)
                            guard raw.utf8.count <= 16_384 else { throw CocoaError(.fileReadCorruptFile) }
                            if let previous = summary.settings[key], previous != raw {
                                throw CocoaError(.fileReadCorruptFile)
                            }
                            summary.settings[key] = raw
                        }
                    }
                    if row.hasPrefix("; printer_settings_id = ") { summary.machine = Self.value(row) }
                    if row.hasPrefix("; print_settings_id = ") { summary.process = Self.value(row) }
                    if row.hasPrefix("; filament_settings_id = ") { summary.filament = Self.value(row) }
                } else if row.hasPrefix("; filament used [mm] = ") {
                    summary.material = Self.value(row)
                } else if row.hasPrefix("; Z_HEIGHT:") {
                    let field = row.dropFirst("; Z_HEIGHT:".count).trimmingCharacters(in: .whitespaces)
                    guard let z = Double(field), z.isFinite else { throw CocoaError(.fileReadCorruptFile) }
                    summary.layers += 1
                    summary.height = z
                    if stopAtMarker { return "" }
                } else if !stopAtMarker && summary.isA1 {
                    summary.xy.marker(row, line: summary.lines, layer: summary.layers, z: summary.height)
                }
            }
            finished = true
            guard summary.commands > 0, !config else { throw CocoaError(.fileReadCorruptFile) }
            return nil
        }

        static func value(_ row: String) -> String {
            String(row.drop { $0 != "=" }.dropFirst().prefix(256)).trimmingCharacters(in: .whitespaces)
        }

        func location(_ command: String?) -> String {
            let z = summary.height.map { " · Z \($0) mm" } ?? ""
            guard let command else { return "End of file · Layer markers \(summary.layers)\(z)" }
            let code = String(command.prefix(160)) + (command.count > 160 ? "…" : "")
            return "Line \(summary.lines) · Layer markers \(summary.layers)\(z)\n\(code)"
        }
    }

    static func inspectBed(_ source: URL, bytes: Int64) throws -> BedReview {
        guard GcodeExport.matchesReport(source, bytes: bytes) else { throw CocoaError(.fileReadCorruptFile) }
        let reader = try Reader(source)
        var report = BedReview()
        while let row = try reader.line() {
            report.consume(row, line: reader.summary.lines)
        }
        try Task.checkCancellation()
        guard GcodeExport.matchesReport(source, bytes: bytes) else { throw CocoaError(.fileReadCorruptFile) }
        report.finish()
        return report
    }

    static func compare(source: URL, bytes: Int64, reference: URL) throws -> Self {
        guard GcodeExport.matchesReport(source, bytes: bytes) else { throw CocoaError(.fileReadCorruptFile) }
        let a = try Reader(source)
        let b = try Reader(reference)
        var code: Difference?
        var height: Difference?
        var ordinal = 0
        while true {
            try Task.checkCancellation()
            let left = try a.next()
            let right = try b.next()
            ordinal += 1
            if height == nil && (a.summary.height != b.summary.height || a.summary.layers != b.summary.layers) {
                height = Difference(ordinal: ordinal, local: a.location(left), reference: b.location(right))
            }
            if left == nil && right == nil { break }
            if code == nil && left != right {
                code = Difference(ordinal: ordinal, local: a.location(left), reference: b.location(right))
            }
        }
        guard GcodeExport.matchesReport(source, bytes: bytes) else { throw CocoaError(.fileReadCorruptFile) }
        return Self(local: a.summary, reference: b.summary, firstCommand: code, firstHeight: height)
    }
}

/// Inspect the private output without changing warning severity or export eligibility.
/// These are file targets, not sensor readings or the processor's internal maximum.
struct BedReview: Sendable {
    struct Target: Equatable, Sendable {
        let command: String
        let celsius: Double
        let line: Int

        var description: String {
            String(format: "%.2f °C", celsius) + " · \(command) · line \(line)"
        }
    }

    struct Series: Sendable {
        var count = 0
        var first: Target?
        var peak: Target?
        var last: Target?

        mutating func record(_ target: Target) {
            count += 1
            if first == nil { first = target }
            if peak == nil || target.celsius > (peak?.celsius ?? 0) { peak = target }
            last = target
        }
    }

    private(set) var setpoints = Series()
    private(set) var waits = Series()
    private(set) var unresolved = 0
    private(set) var plate: String?
    private(set) var flavor: String?
    private(set) var thresholds: [Int?] = []
    private var inConfig = false
    private var blocks = 0
    private var ambiguous = false
    private var keys: Set<String> = []

    // BedType keys in the pinned PrintConfig.hpp. Read the actual sliced values,
    // including user edits. A zero value means unsupported, not a cold print.
    private static let plateKeys = [
        "Supertack Plate": "supertack_plate_temp", "Cool Plate": "cool_plate_temp",
        "Engineering Plate": "eng_plate_temp", "High Temp Plate": "hot_plate_temp",
        "Textured PEI Plate": "textured_plate_temp", "Textured Cool Plate": "textured_cool_plate_temp"
    ]
    private var settings: [String: [Int?]] = [:]
    private(set) var printer: String?
    private(set) var filament: String?

    struct Assessment: Equatable, Sendable {
        let first: Int?
        let later: Int?
        let threshold: Int?
        let target: Int?
        var difference: Int? {
            guard let threshold, let target else { return nil }
            return target - threshold
        }
        var explanation: String {
            guard let difference, difference >= 0 else {
                return "The recorded targets do not fully explain the engine warning. Review the start G-code and filament settings."
            }
            let reason = difference == 0 ? "The bed target reaches the warning threshold."
                : "The bed target is \(difference) °C above the warning threshold."
            guard let first, let later, let target else { return reason }
            if target == max(first, later) {
                return reason + " The peak matches the maximum plate setting for this filament."
            }
            if target > max(first, later) {
                return reason + " The peak exceeds both plate settings. Check the start G-code and custom commands."
            }
            return reason + " The peak is below the higher plate setting. Check the commands in the file."
        }
    }

    func assessment(for index: Int) -> Assessment {
        func setting(_ suffix: String) -> Int? {
            guard let plate, let key = Self.plateKeys[plate], let values = settings[key + suffix],
                  values.indices.contains(index) else { return nil }
            return values[index]
        }
        // Like GCodeProcessor::process_M140/M190, count only S, truncated to integer °C.
        // Never use an unresolved command or an M190 R wait to explain away a warning.
        let peak = setpoints.peak?.celsius
        let target: Int? = peak.flatMap { unresolved == 0 && $0 > 0 && $0 <= Double(Int32.max)
            ? Int($0) : nil }
        return Assessment(first: setting("_initial_layer"), later: setting(""),
                          threshold: threshold(for: index), target: target)
    }

    // The original processor passes zero-based used filament indices via warning.params.
    static func slots(_ details: [String]) -> [Int] {
        var indices = Set<Int>()
        for detail in details {
            for part in detail.split(whereSeparator: \.isNewline) {
                guard let index = Int(part), (0..<256).contains(index) else { continue }
                indices.insert(index)
            }
        }
        return indices.sorted()
    }

    func threshold(for index: Int) -> Int? {
        thresholds.indices.contains(index) ? thresholds[index] : nil
    }

    private mutating func metadata(_ row: String) {
        if row == "; CONFIG_BLOCK_START" {
            blocks += 1
            inConfig = true
        } else if row == "; CONFIG_BLOCK_END" {
            if !inConfig { ambiguous = true }
            inConfig = false
        } else if inConfig && row.utf8.count <= 4096 {
            let pair = row.dropFirst().split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard pair.count == 2 else { return }
            let key = pair[0].trimmingCharacters(in: .whitespaces)
            let plateValue = Self.plateKeys.values.contains { key == $0 || key == $0 + "_initial_layer" }
            guard plateValue || ["temperature_vitrification", "curr_bed_type", "gcode_flavor",
                                 "printer_settings_id", "filament_settings_id"].contains(key) else { return }
            guard keys.insert(key).inserted else { ambiguous = true; return }
            let trim = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\""))
            let value = pair[1].trimmingCharacters(in: trim)
            guard !value.isEmpty else { return }
            if key == "temperature_vitrification" || plateValue {
                // Preserve unknown entries so later filaments never shift slots.
                let fields = value.split(omittingEmptySubsequences: false) { $0 == "," || $0 == ";" }
                guard fields.count <= 256 else { return }
                let values = fields.map { field -> Int? in
                    guard let n = Int(field.trimmingCharacters(in: trim)), n > 0 else { return nil }
                    return n
                }
                if plateValue { settings[key] = values } else { thresholds = values }
            } else if value.count <= 128 {
                switch key {
                case "curr_bed_type": plate = value
                case "printer_settings_id": printer = value
                case "filament_settings_id": filament = value
                default: flavor = value
                }
            }
        }
    }

    mutating func finish() {
        if blocks != 1 || inConfig || ambiguous {
            plate = nil
            flavor = nil
            thresholds = []
            settings = [:]
            printer = nil
            filament = nil
        }
    }

    mutating func consume(_ row: String, line: Int) {
        if row.first == ";" {
            if inConfig || row.hasPrefix("; CONFIG_BLOCK_") { metadata(row) }
            return
        }
        guard let start = row.utf8.first, [77, 109, 78, 110].contains(start) else { return }
        var code = row.prefix { $0 != ";" && $0 != "*" }
        func skipSpaces() { code = code.drop(while: \.isWhitespace) }
        func digits() -> Substring {
            let part = code.prefix { $0.isASCII && $0.isNumber }
            code = code.dropFirst(part.count)
            return part
        }
        if code.first == "N" || code.first == "n" {
            code.removeFirst()
            guard !digits().isEmpty else { return }
            skipSpaces()
        }
        guard code.first == "M" || code.first == "m" else { return }
        code.removeFirst()
        let number = digits()
        guard number == "140" || number == "190" else { return }
        skipSpaces()
        var target: Target?
        var wait = false
        while let letter = code.first {
            guard letter.isASCII, letter.isLetter else { unresolved += 1; return }
            code.removeFirst()
            skipSpaces()
            let rest = code
            if code.first == "+" || code.first == "-" { code.removeFirst() }
            _ = digits()
            if code.first == "." { code.removeFirst(); _ = digits() }
            guard let value = Double(rest[..<code.startIndex]), value.isFinite else { unresolved += 1; return }
            let parameter = letter.uppercased()
            if parameter == "S" || parameter == "R" {
                guard target == nil, value >= 0, parameter == "S" || number == "190" else {
                    unresolved += 1
                    return
                }
                wait = parameter == "R"
                target = Target(command: "M\(number) \(parameter)", celsius: value, line: line)
            }
            skipSpaces()
        }
        guard let target else { unresolved += 1; return }
        if wait { waits.record(target) } else { setpoints.record(target) }
    }
}

#if os(iOS)
import UniformTypeIdentifiers
import OrcaBridge
import SwiftUI
import UIKit

extension SliceWarning {
    var traditionalTimelapseCode: String? {
        if case let .traditionalTimelapse(id) = localExportWarning { return id }
        return nil
    }

    var localExportWarning: LocalExportWarning {
        LocalExportWarning(critical: level == .critical, gcode: source == .gcode, code: code, message: message, detail: detail)
    }
}

extension SliceResult {
    var warningNote: String {
        BedWarningDisplay.statusNote(warnings.map(\.localExportWarning))
    }
}

extension AppEnvironment {
    func exportBlocker(for outcome: CompletedSlice) -> String? {
        GcodeExport.blocker(
            current: slicing.lastOutcome?.jobID == outcome.jobID && canPrintPlate &&
                slicing.lastFailure == nil && !document.isBusy && presets.isReady && !presets.isSelecting &&
                outcome.presetSelection != nil,
            singlePlate: outcome.plateIndex != nil,
            warnings: outcome.result.warnings.map(\.localExportWarning),
            bytes: outcome.result.gcodeBytes
        )
    }

    func exportGcode(_ outcome: CompletedSlice, format: GcodeFormat = .plain) async {
        await commitPendingEdits()
        guard gcodeExport == nil else { return }
        if let reason = exportBlocker(for: outcome) {
            status.report(.slice, reason)
            return
        }
        guard GcodeExport.matchesReport(outcome.outputURL, bytes: outcome.result.gcodeBytes) else {
            status.report(.slice, "G-code is missing or incomplete. Slice again.")
            return
        }
        gcodeExport = GcodeExport(id: outcome.jobID, url: outcome.outputURL, format: format)
    }
}

struct GcodeExportButton<Label: View>: View {
    @Environment(AppEnvironment.self) private var environment
    let outcome: CompletedSlice
    var format: GcodeFormat = .plain
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            Task { await environment.exportGcode(outcome, format: format) }
        } label: {
            label()
        }
        .disabled(environment.exportBlocker(for: outcome) != nil)
        .accessibilityIdentifier(format == .plain ? "slice.exportGcode" : "slice.exportPlate3mf")
    }
}

struct TimelapseReviewButton: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var presented = false
    let codes: [String]

    private var presets: PresetStore { environment.presets }
    private var busy: Bool {
        !presets.isReady || presets.isSelecting || environment.slicing.isSlicing || environment.document.isBusy
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            let paired = TimelapseReview.complete(codes)
            Label("Traditional timelapse may leave surface marks",
                  systemImage: paired ? "exclamationmark.triangle.fill" : "exclamationmark.octagon.fill")
                .font(.subheadline.bold()).foregroundStyle(paired ? Color.orange : Color.red)
            Text(verbatim: codes.joined(separator: " · ")).font(.caption.monospaced()).textSelection(.enabled)
            Text(paired
                 ? "The two codes describe one risk to surface quality. Review it before saving a local file. Export does not change timelapse settings."
                 : "Unexpected timelapse warning records. Local export is blocked. Review the process and slice again.")
                .font(.caption).fixedSize(horizontal: false, vertical: true)
            Button {
                presented = true
            } label: {
                Label("Review Timelapse…", systemImage: "slider.horizontal.3")
                    .frame(minHeight: 44)
            }
            .disabled(busy || !environment.canPrintPlate || environment.slicing.lastFailure != nil)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("slice.reviewTimelapse")
        }
        .sheet(isPresented: $presented) {
            NavigationStack {
                List {
                    Section("Active process") {
                        Text(verbatim: presets.selection.process)
                        Text(TimelapseReview.guidance(presets.editedConfigs[.process] ?? [:]))
                            .accessibilityIdentifier("slice.timelapseGuidance")
                    }
                    SettingsPagesSections(kind: .process, filter: .expert, search: "",
                                          includedKeys: TimelapseReview.keys)
                        .disabled(busy)
                    Section {
                        Text("Edits apply to the active process. Check placement and slice again before exporting.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .navigationTitle("Timelapse")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            Task {
                                await presets.settleEdits()
                                presented = false
                            }
                        }
                    }
                }
            }
        }
    }
}

struct BedReviewButton: View {
    @AppStorage(BedWarningDisplay.key) private var hideBedWarning = false
    @Environment(AppEnvironment.self) private var environment
    let outcome: CompletedSlice
    @State private var presented = false

    private var warnings: [SliceWarning] {
        outcome.result.warnings.filter { $0.localExportWarning == .bedTemperature }
    }

    private var current: Bool {
        environment.slicing.lastOutcome?.jobID == outcome.jobID && environment.canPrintPlate &&
            environment.slicing.lastFailure == nil && !environment.document.isBusy &&
            environment.presets.isReady && !environment.presets.isSelecting
    }

    var body: some View {
        if !warnings.isEmpty {
            if let plate = outcome.plateIndex {
                Button {
                    presented = true
                } label: {
                    Label("Inspect bed temperatures…", systemImage: "thermometer.medium")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("slice.inspectBed")
                .disabled(!current)
                .sheet(isPresented: $presented) {
                    NavigationStack {
                        Group {
                            if current {
                                BedReviewDetails(outcome: outcome, plate: plate, slots: BedReview.slots(warnings.map(\.detail)))
                                    .id(outcome.jobID)
                            } else {
                                Text("Slice this plate again to inspect current temperatures.")
                            }
                        }
                        .navigationTitle("Bed temperatures")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { presented = false }
                            }
                        }
                    }
                }
            } else if !hideBedWarning {
                Text("Slice one plate to inspect its bed temperatures.")
            }
        }
    }
}

private struct BedReviewDetails: View {
    @AppStorage(BedWarningDisplay.key) private var hideBedWarning = false
    @Environment(AppEnvironment.self) private var environment
    let outcome: CompletedSlice
    let plate: Int
    let slots: [Int]
    @State private var report: BedReview?
    @State private var failed = false

    var body: some View {
        Form {
            Section("Plate \(plate + 1) · 1000C001") {
                if let reason = environment.exportBlocker(for: outcome) {
                    Label(reason, systemImage: "exclamationmark.octagon.fill")
                        .foregroundStyle(.red)
                } else {
                    Label("This warning allows local export. Check the enclosure and filament before printing.",
                          systemImage: "exclamationmark.triangle")
                }
                Text("High bed temperatures can increase the risk of a nozzle clog in an enclosed printer. On an open printer, check the plate and material settings. Use the manufacturer’s ventilation guidance for enclosed printers.")
            }
            Section {
                Toggle("Don’t show this warning again", isOn: $hideBedWarning)
                    .accessibilityIdentifier("slice.hideBedWarning")
            } footer: {
                Text("Hides 1000C001 for all locally sliced profiles on this iPad. You can show it again in Preferences → General. Temperature settings and safety checks stay active.")
            }
            if let report {
                Section("Filaments flagged by the engine") {
                    if slots.isEmpty { Text("Filament slots unavailable") }
                    ForEach(slots, id: \.self) { slot in
                        let reading = report.assessment(for: slot)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Filament \(slot + 1)").font(.headline)
                            if slot == 0, report.thresholds.count == 1, let filament = report.filament {
                                Text(verbatim: filament)
                            }
                            LabeledContent("First layer", value: degrees(reading.first))
                            LabeledContent("Other layers", value: degrees(reading.later))
                            LabeledContent("File peak (S)", value: degrees(reading.target))
                            LabeledContent("Warning threshold", value: degrees(reading.threshold))
                            Text(reading.explanation).font(.callout)
                        }
                    }
                    Text("Vitrification temperatures come from the embedded slice configuration. They are not recommended bed settings.")
                        .font(.footnote)
                }
                Section("Recorded settings") {
                    LabeledContent("Printer", value: report.printer ?? "Unknown")
                    LabeledContent("Plate type", value: report.plate ?? "Unknown")
                    LabeledContent("G-code flavor", value: report.flavor ?? "Unknown")
                }
                series("M140 / M190 S targets", report.setpoints)
                if report.waits.count > 0 { series("M190 R targets", report.waits) }
                Section("Reading the result") {
                    if report.unresolved > 0 {
                        Text("Unresolved bed commands: \(report.unresolved). Values may be incomplete.")
                            .foregroundStyle(.orange)
                    }
                    Text("OrcaSlicer checks the highest whole-degree M140 S or M190 S target against each used filament. An equal value also triggers the warning. M190 R waits are shown separately. Actual temperatures depend on the printer. This review keeps all warnings.")
                }
            } else if failed {
                Text("The slice file is missing, changed or unreadable. Slice this plate again.")
            } else {
                ProgressView("Reading bed commands…")
            }
        }
        .task {
            guard report == nil, !failed else { return }
            let source = outcome.outputURL
            let bytes = outcome.result.gcodeBytes
            let worker = Task.detached(priority: .userInitiated) {
                try GcodeComparison.inspectBed(source, bytes: bytes)
            }
            let result = await withTaskCancellationHandler {
                await worker.result
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let value): report = value
            case .failure: failed = true
            }
        }
    }

    private func degrees(_ value: Int?) -> String { value.map { "\($0) °C" } ?? "Unknown" }

    private func series(_ title: String, _ series: BedReview.Series) -> some View {
        Section(title) {
            LabeledContent("Commands", value: String(series.count))
            if let peak = series.peak {
                LabeledContent("Highest", value: peak.description)
                if series.count > 1, let first = series.first, let last = series.last {
                    LabeledContent("First", value: first.description)
                    LabeledContent("Last", value: last.description)
                }
            } else {
                Text("No numeric target found.")
            }
        }
    }
}

@MainActor @Observable
final class ComparisonSession {
    var reference: OpenToolpath?
    var result: GcodeComparison?
    var layers: GcodeComparison.LayerReport?
}

struct PreviewComparisonSheet: View {
    @Environment(\.dismiss) private var dismiss
    let store: GcodePreviewStore
    let session: ComparisonSession
    let inspect: (Int) -> Void

    var body: some View {
        NavigationStack {
            Form {
                if let url = store.loadedURL, store.sections.isEmpty,
                   let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize {
                    LabeledContent("Preview", value: store.externalFile?.title ?? url.lastPathComponent)
                    DesktopGcodeReview(source: url, bytes: Int64(size), session: session,
                                       store: store, inspect: inspect)
                } else {
                    Text("Open a single plate to compare its toolpath.")
                }
            }
            .navigationTitle("Compare G-code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private struct DesktopGcodeReview: View {
    let source: URL
    let bytes: Int64
    let session: ComparisonSession
    var store: GcodePreviewStore? = nil
    var inspect: ((Int) -> Void)? = nil

    private enum Scan: Sendable { case summary, layers }
    private enum Output: Sendable {
        case summary(GcodeComparison)
        case layers(GcodeComparison.LayerReport)
    }
    @State private var choosing = false
    @State private var opening: ToolpathOpen?
    @State private var scan: Scan?
    @State private var errorText: String?

    var body: some View {
        Section {
            if scan != nil {
                ProgressView("Comparing G-code…")
                Button("Cancel comparison") { scan = nil }
            } else {
                Button { choosing = true } label: {
                    Label("Compare with desktop G-code…", systemImage: "doc.on.doc")
                        .frame(minHeight: 44)
                }
                .disabled(opening != nil)
                .accessibilityIdentifier("slice.compareDesktop")
                if let file = session.reference {
                    LabeledContent("Reference", value: file.title)
                    ArchiveReportButton(file: file)
                    if file.source.entries.count > 1 {
                        Button("Change reference plate…") {
                            opening = ToolpathOpen(url: file.source.file, source: file.source)
                        }
                    }
                    if session.result == nil { Button("Compare again") { scan = .summary } }
                    Button("Clear comparison") {
                        session.reference = nil
                        session.result = nil
                        session.layers = nil
                        errorText = nil
                    }
                }
            }
            if let errorText { Text(errorText).foregroundStyle(.red) }
            if let result = session.result {
                summary(result)
                if let report = session.layers {
                    differences(report, markers: result.local.layers)
                } else if scan == nil && (result.local.layers > 0 || result.reference.layers > 0) {
                    Button("Compare by layer") { scan = .layers }
                        .disabled(opening != nil)
                }
            }
        } header: {
            Text("Desktop comparison")
        } footer: {
            Text("Choose G-code or a plate from a .gcode.3mf of the same model. Commands ignore comments and outer whitespace. Layers align by Z marker order. Selected settings compare as text. Matching text does not certify printer safety.")
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: GcodeTypes.preview) { selection in
            do { opening = ToolpathOpen(url: try selection.get()) }
            catch { errorText = "Could not open the reference file." }
        }
        .modifier(PlateFileLoader(request: $opening) { file in
            session.reference = file
            session.result = nil
            session.layers = nil
            scan = .summary
        })
        .task(id: scan) {
            guard let mode = scan, let file = session.reference else { return }
            errorText = nil
            let local = source, count = bytes
            let worker = Task.detached(priority: .userInitiated) { () throws -> Output in
                defer { withExtendedLifetime(file) {} }
                switch mode {
                case .summary:
                    return .summary(try GcodeComparison.compare(source: local, bytes: count, reference: file.url))
                case .layers:
                    return .layers(try GcodeComparison.compareLayers(source: local, bytes: count, reference: file.url))
                }
            }
            let answer = await withTaskCancellationHandler {
                await worker.result
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled, scan == mode, session.reference === file else { return }
            scan = nil
            switch answer {
            case .success(.summary(let value)): session.result = value
            case .success(.layers(let value)): session.layers = value
            case .failure: errorText = "Comparison failed. Check both files for missing, binary or incomplete data."
            }
        }
    }

    @ViewBuilder private func summary(_ result: GcodeComparison) -> some View {
        Label(result.firstCommand == nil ? "Command text matches" : "Command text differs",
              systemImage: result.firstCommand == nil ? "equal" : "notequal")
        if let difference = result.firstCommand {
            differenceRows("First different command", difference)
        }
        if let difference = result.firstHeight {
            differenceRows("Layer marker offset at command", difference)
            if session.layers == nil {
                Text("Use Compare by layer to check Z values independently of command order.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        if result.local.isA1 || result.reference.isA1 {
            DisclosureGroup("A1 XY paths") {
                if result.local.isA1 { paths(store == nil ? "iPad slice" : "Preview", result.local, local: true) }
                if result.reference.isA1 { paths("Reference file", result.reference, local: false) }
                Text("Checks marked paths against the 256 mm square. Line width, offsets and machine clearance are excluded. Firmware may skip conditional moves.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("slice.compareXY")
            DisclosureGroup("A1 print progress (M73)") {
                if result.local.isA1 { progress(store == nil ? "iPad slice" : "Preview", result.local) }
                if result.reference.isA1 { progress("Reference file", result.reference) }
                Text("Different machine limits can change progress timing even when the toolpaths match.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("slice.compareProgress")
            DisclosureGroup("A1 acceleration (mm/s²)") {
                if result.local.isA1 { acceleration(store == nil ? "iPad slice" : "Preview", result.local) }
                if result.reference.isA1 { acceleration("Reference file", result.reference) }
                Text("Values come from the files. Desktop CLI printer changes can reduce X, Y and travel to 6000. This comparison cannot verify firmware limits.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("slice.compareAcceleration")
        }
        details(store == nil ? "iPad slice" : "Preview", result.local)
        details("Reference file", result.reference)
        let keys = result.changedSettings
        if !keys.isEmpty {
            DisclosureGroup("Different or missing settings (\(keys.count))") {
                ForEach(keys, id: \.self) { key in
                    VStack(alignment: .leading) {
                        Text(verbatim: key).bold()
                        LabeledContent("Current", value: result.local.settings[key] ?? "Not recorded")
                        LabeledContent("Reference", value: result.reference.settings[key] ?? "Not recorded")
                    }.textSelection(.enabled)
                }
            }
        }
    }

    @ViewBuilder private func differences(_ report: GcodeComparison.LayerReport, markers: Int) -> some View {
        if let layer = report.firstHeightDifference {
            LabeledContent("Missing or different Z values", value: String(report.heightDifferences))
            LabeledContent("First affected layer", value: String(layer))
        } else if markers > 0 {
            Label("Layer Z values match", systemImage: "equal")
        } else {
            Text("No layer Z markers to compare.")
        }
        Text("Different sections · \(report.changed)")
        if report.rows.count < report.changed { Text("Showing the first \(report.rows.count) differences.") }
        ForEach(report.rows) { row in
            DisclosureGroup(row.id == 0 ? "Before first layer" : "Layer \(row.id)") {
                if row.id > 0 {
                    LabeledContent("Current Z", value: row.leftZ.map { "\($0) mm" } ?? "Missing")
                    LabeledContent("Reference Z", value: row.rightZ.map { "\($0) mm" } ?? "Missing")
                }
                LabeledContent("Commands · current / reference", value: "\(row.leftCount) / \(row.rightCount)")
                if let first = row.first { differenceRows("First difference in section", first) }
                if let store, let inspect,
                   let index = GcodeComparison.previewIndex(row, layerCount: store.layerCount,
                       markerCount: markers, height: { store.layer(at: $0)?.z }) {
                    Button("Show layer \(row.id) in Preview") { inspect(index) }.frame(minHeight: 44)
                }
            }
        }
    }

    private func differenceRows(_ title: String, _ diff: GcodeComparison.Difference) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(title) \(diff.ordinal)").bold()
            Text(store == nil ? "iPad" : "Preview").font(.caption)
            Text(verbatim: diff.local).font(.system(.caption, design: .monospaced))
            Text("Reference").font(.caption)
            Text(verbatim: diff.reference).font(.system(.caption, design: .monospaced))
        }
        .textSelection(.enabled)
    }

    private func paths(_ title: String, _ info: GcodeComparison.Summary, local: Bool) -> some View {
        let audit = info.xy
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            LabeledContent("Checked moves / arcs", value: "\(audit.moves) / \(audit.arcs)")
            LabeledContent("Conditional blocks", value: String(audit.scripts))
            if let area = audit.levelingArea {
                LabeledContent("Bed leveling area (mm)", value: area)
                    .font(.caption.monospaced())
            }
            if audit.incomplete {
                Label("Incomplete path coverage", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
            ForEach(audit.findings) { finding in
                VStack(alignment: .leading, spacing: 4) {
                    if let script = finding.script { Text(script.rawValue).font(.subheadline.bold()) }
                    Label(finding.issue.rawValue, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text("First occurrence · Line \(finding.line) · Layer \(finding.layer)").font(.caption)
                    if let command = finding.command {
                        Text(verbatim: command).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    }
                    if local, let store, let inspect,
                       let index = GcodeComparison.previewIndex(layer: finding.layer, z: finding.z,
                           layerCount: store.layerCount, markerCount: info.layers, height: { store.layer(at: $0)?.z }) {
                        Button("Show layer \(finding.layer) in Preview") { inspect(index) }
                            .buttonStyle(.borderless).frame(minHeight: 44)
                    }
                }
            }
        }
    }

    private func progress(_ title: String, _ info: GcodeComparison.Summary) -> some View {
        let audit = info.progress
        let disabled = info.settings["disable_m73"] == "1"
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            LabeledContent("Progress updates", value: String(audit.updates))
            LabeledContent("Layer notices / markers", value: "\(audit.notices) / \(info.layers)")
            if disabled { Text("Progress disabled in profile").foregroundStyle(.secondary) }
            if let start = audit.initialMinutes, let percent = audit.percent, let minutes = audit.minutes {
                LabeledContent("Initial estimate", value: "\(start) min")
                LabeledContent("Last update", value: "\(percent)% · \(minutes) min left")
            }
            ForEach(audit.review(layers: info.layers, disabled: disabled), id: \.self) { message in
                Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
    }

    private func acceleration(_ title: String, _ info: GcodeComparison.Summary) -> some View {
        let audit = info.acceleration
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            ForEach(A1AccelerationReview.axes, id: \.self) { axis in
                let value = A1AccelerationReview.declared(axis, in: info.settings)
                let code = A1AccelerationReview.command(axis)
                LabeledContent(code, value: audit.initial[axis]?.label ?? "Missing at startup")
                LabeledContent("Peak", value: audit.peaks[axis]?.label ?? "Missing")
                    .font(.caption)
                LabeledContent("Profile / stock A1", value: [value, A1AccelerationReview.catalog[axis]]
                    .map { reading in reading.map { String(format: "%g", $0) } ?? "Unknown" }
                    .joined(separator: " / "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            LabeledContent("Peak shared M204 S", value: audit.peaks["S"]?.label ?? "Not recorded")
            ForEach(audit.review(info.settings), id: \.self) { message in
                Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            }
        }
    }

    private func details(_ title: String, _ info: GcodeComparison.Summary) -> some View {
        DisclosureGroup(title) {
            LabeledContent("Commands", value: String(info.commands))
            LabeledContent("Layer markers", value: String(info.layers))
            LabeledContent("Filament used (mm)", value: info.material ?? "Unknown")
            LabeledContent("Printer", value: info.machine ?? "Unknown")
            LabeledContent("Filament", value: info.filament ?? "Unknown")
            LabeledContent("Process", value: info.process ?? "Unknown")
        }
    }
}

/// The export picker acknowledges a handoff, not a byte-for-byte readback.
/// Require a separate, explicit selection before reporting a verified file.
private struct SavedGcodeReview: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let snapshot: GcodeCopy
    let jobID: UInt64
    let back: () -> Void
    @State private var choosing = false
    @State private var selected: URL?
    @State private var result: GcodeCopy.Readback?
    @State private var checkedName: String?

    var body: some View {
        Section {
            LabeledContent("Submitted name", value: snapshot.url.lastPathComponent)
            LabeledContent("Expected size", value: "\(snapshot.bytes) bytes")
            if let checkedName { LabeledContent("Checked file", value: checkedName) }
            if let result {
                switch result {
                case .match:
                    Label("All bytes match the exported snapshot.", systemImage: "checkmark.circle")
                case .differentSize(let actual):
                    Label("Size mismatch. The selected file has \(actual) bytes.", systemImage: "exclamationmark.triangle")
                case .differentContents:
                    Label("Same size, different data. Do not use this copy.", systemImage: "exclamationmark.triangle")
                case .unreadable:
                    Text("Could not read the file. Choose a complete, locally available copy.")
                }
            }
            if selected != nil {
                ProgressView("Comparing every byte…")
                Button("Cancel verification") { selected = nil }
            } else {
                Button {
                    choosing = true
                } label: {
                    Label("Verify saved file…", systemImage: "doc.viewfinder").frame(minHeight: 44)
                }
                .accessibilityIdentifier("slice.verifySavedFile")
                if result == .match {
                    Button {
                        environment.toolpathOpen = ToolpathOpen(url: snapshot.url, retainedCopy: snapshot)
                        dismiss()
                    } label: {
                        Label("Preview verified copy", systemImage: "square.3.layers.3d")
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("slice.previewVerified")
                }
                Button("Return to export review", action: back)
            }
        } header: {
            Text("Files accepted the copy")
        } footer: {
            Text("For offline verification, reopen the saved file under On My iPad. A match confirms file contents only. It does not validate print settings or printer limits.")
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.data]) { selection in
            if environment.slicing.lastOutcome?.jobID == jobID {
                environment.plateChecks.readback(job: jobID, packaged: ToolpathOpen.packaged(snapshot.url),
                                                 matches: false)
            }
            result = nil
            checkedName = nil
            switch selection {
            case .success(let url): selected = url
            case .failure: result = .unreadable
            }
        }
        .task(id: selected) {
            guard let url = selected else { return }
            let copy = snapshot
            let worker = Task.detached(priority: .userInitiated) {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return try copy.checkSaved(url)
            }
            let readback = await withTaskCancellationHandler {
                await worker.result
            } onCancel: { worker.cancel() }
            guard !Task.isCancelled, selected == url else { return }
            checkedName = url.lastPathComponent
            selected = nil
            result = (try? readback.get()) ?? .unreadable
            if environment.slicing.lastOutcome?.jobID == jobID {
                environment.plateChecks.readback(job: jobID, packaged: ToolpathOpen.packaged(copy.url),
                                                 matches: result == .match)
            }
        }
    }
}

struct GcodeExportReview: View {
    @AppStorage(BedWarningDisplay.key) private var hideBedWarning = false
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let request: GcodeExport
    @State private var format: GcodeFormat
    @State private var name: String
    @State private var preparing = false
    @State private var copy: GcodeCopy?
    @State private var failure: String?
    @State private var comparison = ComparisonSession()
    @State private var submitted: GcodeCopy?
    @State private var acknowledgedJob: UInt64?

    private func reviewed(_ outcome: CompletedSlice) -> Bool {
        GcodeExport.reviewed(outcome.result.warnings.map(\.localExportWarning),
                             acknowledged: acknowledgedJob == outcome.jobID)
    }

    init(request: GcodeExport) {
        self.request = request
        _format = State(initialValue: request.format)
        _name = State(initialValue: request.url.deletingPathExtension().lastPathComponent)
    }

    private var current: CompletedSlice? {
        guard let result = environment.slicing.lastOutcome, result.jobID == request.id,
              result.outputURL == request.url else { return nil }
        return result
    }

    var body: some View {
        NavigationStack {
            Form {
                if let submitted {
                    SavedGcodeReview(snapshot: submitted, jobID: request.id) {
                        self.submitted = nil
                    }
                } else if let outcome = current {
                    let blocker = environment.exportBlocker(for: outcome)
                    let isReviewed = reviewed(outcome)
                    let saveDisabled = preparing || copy != nil || !isReviewed || blocker != nil ||
                        (format == .sliced3mf && outcome.packageJob == nil) ||
                        GcodeExport.filename(name, format: format) == nil
                    review(outcome)
                    if blocker == nil {
                        DesktopGcodeReview(source: request.url, bytes: outcome.result.gcodeBytes, session: comparison)
                            .disabled(preparing)
                    }
                    if !preparing, let reason = blocker {
                        Label(reason, systemImage: "exclamationmark.triangle")
                    }
                    if let failure { Text(failure).foregroundStyle(.red) }
                    if blocker == nil && !isReviewed {
                        Text("Turn on “I understand the risk” above to enable Save to Files.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        guard !preparing, copy == nil else { return }
                        preparing = true
                        Task { await prepare(outcome) }
                    } label: {
                        Group {
                            if preparing {
                                ProgressView(format == .plain ? "Checking copy…" : "Packaging and verifying plate…")
                            } else {
                                Label("Save to Files…", systemImage: "folder")
                            }
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(saveDisabled ? Color.primary : Color.white)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(Color(uiColor: saveDisabled ? .systemGray2 : .systemBlue),
                                    in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .disabled(saveDisabled)
                    .accessibilityIdentifier("slice.saveCopy")
                } else {
                    Text("This slice is no longer available. Close this sheet and slice again.")
                }
            }
            .navigationTitle("Export G-code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(submitted == nil ? "Cancel" : "Done") { dismiss() }.disabled(preparing)
                }
            }
        }
        .interactiveDismissDisabled(preparing)
        .sheet(item: $copy) { item in
            FilesCopyPicker(copy: item) { success in
                if success {
                    if environment.slicing.lastOutcome?.jobID == request.id {
                        environment.plateChecks.readback(job: request.id, packaged: ToolpathOpen.packaged(item.url),
                                                         matches: false)
                    }
                    submitted = item
                }
                copy = nil
            }
        }
    }

    @ViewBuilder
    private func review(_ outcome: CompletedSlice) -> some View {
        Section("File") {
            Picker("Format", selection: $format) {
                Text("G-code").tag(GcodeFormat.plain)
                Text("Sliced 3MF").tag(GcodeFormat.sliced3mf)
            }
            .pickerStyle(.segmented)
            .disabled(preparing)
            .accessibilityIdentifier("slice.exportFormat")
            .onChange(of: format) { failure = nil }
            if format == .sliced3mf {
                Text(outcome.packageJob == nil
                     ? "Slice the current plate again to create a sliced 3MF."
                     : "Packages this plate as plate 1 with the reviewed G-code and slice settings. No new slice is needed.")
                    .font(.footnote)
            }
            TextField("File name", text: $name)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(preparing)
            if let filename = GcodeExport.filename(name, format: format) {
                LabeledContent("Copy", value: filename)
            } else {
                Text("Enter a short file name without path separators or extensions. The app adds \(format.rawValue).")
                    .foregroundStyle(.red)
            }
            LabeledContent("G-code size", value: "\(outcome.result.gcodeBytes) bytes")
            if let plate = outcome.plateIndex { LabeledContent("Plate", value: String(plate + 1)) }
            LabeledContent("Estimated print time", value: String(format: "%.1f min", outcome.result.timeEstimateSeconds / 60))
        }
        if let selection = outcome.presetSelection {
            Section("Slice presets") {
                LabeledContent("Printer", value: selection.machine)
                LabeledContent("Filament preset", value: selection.filament)
                LabeledContent("Process", value: selection.process)
            }
        }
        let list = SliceWarningsList(warnings: outcome.result.warnings, hideBedWarning: hideBedWarning)
        let hasBedReview = outcome.result.warnings.contains { $0.localExportWarning == .bedTemperature }
        if !list.warnings.isEmpty || hasBedReview {
            Section(list.warnings.isEmpty ? "Bed temperatures" : "Slicing warnings") {
                list
                if TimelapseReview.complete(outcome.result.warnings.compactMap(\.traditionalTimelapseCode)),
                   environment.exportBlocker(for: outcome) == nil {
                    Toggle("I understand the risk of surface marks with traditional timelapse",
                           isOn: Binding(get: { acknowledgedJob == outcome.jobID },
                                         set: { acknowledgedJob = $0 ? outcome.jobID : nil }))
                        .disabled(preparing)
                        .accessibilityIdentifier("slice.acknowledgeTimelapse")
                }
                BedReviewButton(outcome: outcome)
                if hasBedReview && !hideBedWarning,
                   environment.exportBlocker(for: outcome) == nil {
                    Text("Saving a local copy keeps the original bed settings. Check the clogging risk before printing.")
                        .font(.footnote)
                }
            }
        }
    }

    private func prepare(_ outcome: CompletedSlice) async {
        defer { preparing = false }
        failure = nil
        await environment.commitPendingEdits()
        guard current != nil, environment.exportBlocker(for: outcome) == nil, reviewed(outcome) else { return }
        let source = request.url
        let bytes = outcome.result.gcodeBytes
        let requestedName = name
        do {
            let item: GcodeCopy
            switch format {
            case .plain:
                item = try await Task.detached(priority: .userInitiated) {
                    try GcodeCopy.prepare(source: source, name: requestedName, bytes: bytes)
                }.value
            case .sliced3mf:
                item = try await package(outcome, name: requestedName)
            }
            guard !Task.isCancelled, current != nil, reviewed(outcome), environment.exportBlocker(for: outcome) == nil,
                  environment.gcodeExport?.id == request.id else { return }
            copy = item
        } catch PackageError.plateReport {
            failure = "Could not verify the sliced 3MF plate bounds and warnings. Nothing was saved. Slice again."
        } catch {
            failure = format == .plain
                ? "Could not verify the G-code copy. Check available storage and slice again."
                : "Could not create or verify the sliced 3MF. Check available storage and slice the active plate again."
        }
    }

    private enum PackageError: Error { case plateReport }

    private func package(_ outcome: CompletedSlice, name: String) async throws -> GcodeCopy {
        let document = environment.document
        let presets = environment.presets
        guard let plate = outcome.plateIndex, let job = outcome.packageJob,
              let engine = presets.engineForSlicing,
              let input = document.beginSlicing() else { throw CocoaError(.fileReadCorruptFile) }
        defer { document.finishSlicing() }
        guard input.snapshot.sceneRevision == outcome.sourceRevision,
              input.snapshot.currentPlate == plate else { throw CocoaError(.fileReadCorruptFile) }
        let source = outcome.outputURL
        let bytes = outcome.result.gcodeBytes
        // Only processor warnings are serialized. Validation and step warnings
        // remain part of the live review, never inferred from the archive.
        let expected = outcome.result.warnings.filter { $0.source == .gcode }.map {
            ArchivePlateInfo.Warning.fromBridge(code: $0.code, message: $0.message, level: $0.level.rawValue)
        }
        var result: Result<GcodeCopy, Error>?
        await presets.withExclusiveSession {
            result = await Task.detached(priority: .userInitiated) {
                guard GcodeExport.matchesReport(source, bytes: bytes) else { throw CocoaError(.fileReadCorruptFile) }
                return try GcodeCopy.package(name: name) { destination in
                    let size = try input.plater.packagePlate(index: plate, source: source.path, bytes: bytes,
                                                             destination: destination.path, presets: engine, job: job)
                    let metadata = EngineGcode.sliceInfo(path: destination.path)
                    guard ArchivePlateInfo.matchesLocalReport(metadata, expected: expected) else {
                        throw PackageError.plateReport
                    }
                    return size
                }
            }.result
        }
        guard let result else { throw CocoaError(.fileReadCorruptFile) }
        return try result.get()
    }
}

protocol FilesCopySource {
    var url: URL { get }
}

extension GcodeCopy: FilesCopySource {}

struct FilesCopyPicker: UIViewControllerRepresentable {
    // Keep ownership of any temporary copy through picker completion.
    let copy: any FilesCopySource
    let finish: (Bool) -> Void

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let owner: FilesCopyPicker
        init(_ owner: FilesCopyPicker) { self.owner = owner }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            owner.finish(!urls.isEmpty)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            owner.finish(false)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let url = copy.url
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}
#endif
