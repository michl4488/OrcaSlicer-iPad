// SPDX-License-Identifier: AGPL-3.0-only
func checkPlateFiles() throws {
    let files = FileManager.default
    let scratch = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try files.createDirectory(at: scratch, withIntermediateDirectories: false)
    defer { try? files.removeItem(at: scratch) }
    let archive = scratch.appendingPathComponent("Two.GCODE.3MF")
    let plain = scratch.appendingPathComponent("One.gcode")
    let data = Data("G1 X1\n".utf8)
    try data.write(to: archive)
    try data.write(to: plain)
    precondition(ToolpathOpen.accepts(archive) && ToolpathOpen.accepts(plain))
    precondition(!ToolpathOpen.accepts(scratch.appendingPathComponent("project.3mf")))
    precondition(!ToolpathOpen.accepts(URL(string: "https://example.invalid/job.gcode")!))
    let copy = try PlateFileSource(plain) { _ in preconditionFailure("plain file listed as ZIP") }
    let original = try OpenToolpath(source: copy, plate: nil) { _, _, _ in preconditionFailure() }
    precondition(original.url != plain && !copy.packaged)
    let directory: URL
    do {
        let input = try PlateFileSource(archive) { _ in [6, 0, 6] }
        directory = input.file.deletingLastPathComponent()
        precondition(input.entries.map(\.id) == [1, 3])
        let first = try OpenToolpath(source: input, plate: 1) { _, _, url in try data.write(to: url) }
        let third = try OpenToolpath(source: input, plate: 3) { _, _, url in try data.write(to: url) }
        precondition(first.url != third.url && first.title != third.title)
        let missing = try? OpenToolpath(source: input, plate: 2) { _, _, _ in preconditionFailure() }
        precondition(missing == nil)
        let bad = try? OpenToolpath(source: input, plate: 1) { _, _, url in try data.dropLast().write(to: url) }
        precondition(bad == nil)
        let saved = try Data(contentsOf: first.url)
        precondition(saved == data)
    }
    precondition(!files.fileExists(atPath: directory.path))
    precondition(files.fileExists(atPath: original.url.path))
    print("Private plate snapshots, selection and cleanup passed.")
}

try checkPlateFiles()
