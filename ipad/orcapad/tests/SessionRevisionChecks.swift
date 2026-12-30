// SPDX-License-Identifier: AGPL-3.0-only
let a = SceneRevision(document: 1, revision: 3)
let b = SceneRevision(document: 2, revision: 3)
let edited = SceneRevision(document: 1, revision: 4)
precondition(Set([a, b, edited, a]).count == 3)
let saved = SessionRevision(scene: a, config: 7)
precondition(saved != SessionRevision(scene: b, config: 7))
precondition(saved != SessionRevision(scene: edited, config: 7))
precondition(saved != SessionRevision(scene: a, config: 8))
precondition(saved == SessionRevision(scene: a, config: 7))

func exerciseArchive() throws {
    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: root) }
    let folder = root.appendingPathComponent("Autosave", isDirectory: true)
    let target = folder.appendingPathComponent("autosave.3mf")
    let original = Data("previous engine output".utf8)
    let next = Data("new engine output".utf8)
    try SessionArchive.write(to: target) { url in
        precondition(url != target && url.pathExtension == "3mf")
        try original.write(to: url)
    }
    for fault in 0..<3 {
        do {
            try SessionArchive.write(to: target) { url in
                if fault == 0 { return }
                if fault == 1 { try Data().write(to: url); return }
                try next.prefix(2).write(to: url)
                throw CocoaError(.fileWriteOutOfSpace)
            }
            preconditionFailure("Incomplete autosave was installed")
        } catch {
            let bytes = try Data(contentsOf: target)
            let names = try files.contentsOfDirectory(atPath: folder.path)
            precondition(bytes == original && names == ["autosave.3mf"])
        }
    }
    try SessionArchive.write(to: target) { try next.write(to: $0) }
    let updated = try Data(contentsOf: target)
    precondition(updated == next)
    try SessionArchive.retainFailedRestore(target)
    let names = try files.contentsOfDirectory(atPath: folder.path)
    precondition(names.count == 1 && names[0].hasPrefix("recovery-") && names[0].hasSuffix(".3mf"))
    let preserved = try Data(contentsOf: folder.appendingPathComponent(names[0]))
    precondition(preserved == next && !files.fileExists(atPath: target.path))
    try original.write(to: target)
    try original.write(to: folder.appendingPathComponent("recovery-invalid.3mf"))
    try files.createSymbolicLink(at: folder.appendingPathComponent("recovery-\(UUID().uuidString).3mf"),
                                 withDestinationURL: target)
    let available = try SessionArchive.recoveries(beside: target)
    precondition(available.count == 1 && available[0].url.lastPathComponent == names[0])
    precondition(available[0].bytes == Int64(next.count))
}
try exerciseArchive()

func exerciseProjectFiles() throws {
    precondition(ProjectFile.baseName("  Cabinet.v2.3MF ") == "Cabinet.v2")
    precondition(ProjectFile.baseName("Plate 0.4") == "Plate 0.4")
    for invalid in ["", "  ", ".", "..", ".3mf", ".hidden", "../outside", "A/B", "A:B",
                    "bad\u{0}name", "sliced.GCODE.3mf", "part.3mf.3mf", String(repeating: "A", count: 252)] {
        precondition(ProjectFile.baseName(invalid) == nil)
    }

    let files = FileManager.default
    let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: root) }
    let project = ProjectFile(url: root.appendingPathComponent("Cabinet.v2.3mf"))
    let first = Data("saved".utf8)
    let second = Data("second".utf8)
    let originalURL = try project.save { try first.write(to: $0) }
    precondition(originalURL == project.url)
    guard let approved = project.existing else { preconditionFailure("Missing project") }
    let copy = try project.save { try second.write(to: $0) }
    let another = try project.save { try second.write(to: $0) }
    precondition(copy.lastPathComponent == "Cabinet.v2 (2).3mf")
    precondition(another.lastPathComponent == "Cabinet.v2 (3).3mf")
    do {
        _ = try project.save(replacing: approved) { staging in
            try second.write(to: staging)
            throw CocoaError(.fileWriteOutOfSpace)
        }
        preconditionFailure("Partial project installed")
    } catch let error as CocoaError where error.code == .fileWriteOutOfSpace {}
    let unchanged = try Data(contentsOf: project.url)
    precondition(unchanged == first)
    _ = try project.save(replacing: approved) { try second.write(to: $0) }
    do {
        _ = try project.save(replacing: approved) { try first.write(to: $0) }
        preconditionFailure("Stale replacement accepted")
    } catch let error as CocoaError where error.code == .fileWriteFileExists {}
    guard let current = project.existing else { preconditionFailure("Missing replacement") }
    do {
        _ = try project.save(replacing: current) { staging in
            try first.write(to: staging)
            try Data("external".utf8).write(to: project.url, options: .atomic)
        }
        preconditionFailure("External file change ignored")
    } catch let error as CocoaError where error.code == .fileWriteFileExists {}
    let entries = try files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
    precondition(entries.count == 3)
    for entry in entries {
        let bytes = try Data(contentsOf: entry)
        precondition(bytes == (entry.lastPathComponent == originalURL.lastPathComponent ? Data("external".utf8) : second))
    }
}
try exerciseProjectFiles()
