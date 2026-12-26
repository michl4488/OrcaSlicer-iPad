// SPDX-License-Identifier: AGPL-3.0-only
// Run on the Mac before compiling the device engine.
import Foundation

@main
struct ExportChecks {
    static func main() throws {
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
        print("G-code export: \(cases) policy checks and four file checks passed.")
    }
}
