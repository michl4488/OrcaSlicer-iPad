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
