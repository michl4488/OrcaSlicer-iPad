// SPDX-License-Identifier: AGPL-3.0-only
// Run on the Mac before compiling the device engine.
import Foundation

@main
struct ExportChecks {
    static func main() throws {
        try checkComparison()
        var cases = 0
        for current in [false, true] {
            for single in [false, true] {
                for critical in [false, true] {
                    for bytes: Int64 in [-1, 0, 1] {
                        let reason = GcodeExport.blocker(
                            current: current, singlePlate: single, critical: critical, bytes: bytes
                        )
                        precondition((reason == nil) == (current && single && !critical && bytes == 1))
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
        try payload.write(to: saved)
        let verified = try copy.checkSaved(saved)
        precondition(verified == .match)
        var changed = payload
        changed[changed.count - 1] = 66
        try changed.write(to: saved)
        let edited = try copy.checkSaved(saved)
        precondition(edited == .differentContents)
        try changed.prefix(100).write(to: saved)
        let shorter = try copy.checkSaved(saved)
        precondition(shorter == .differentSize(100))
        try changed.write(to: copy.url)
        let corrupted = try GcodeCopy.identical(source, copy.url, bytes: bytes)
        precondition(!corrupted)
        try changed.prefix(100).write(to: copy.url)
        let truncated = try GcodeCopy.identical(source, copy.url, bytes: bytes)
        precondition(!truncated)
        return copy.url.deletingLastPathComponent()
    }
}
