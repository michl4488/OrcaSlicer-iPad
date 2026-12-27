// SPDX-License-Identifier: AGPL-3.0-only
// Run together with PresetFiles.swift using the Swift interpreter.
func checkPresetFolders() throws {
    let manager = FileManager.default
    let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try manager.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? manager.removeItem(at: root) }
    func directory(_ name: String) throws {
        try manager.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
    }
    func index(_ name: String) throws {
        try Data("{}".utf8).write(to: root.appendingPathComponent(name + ".json"))
    }
    try index("Loose")
    try directory("Empty")
    try directory("Empty/Nested")
    try index("Empty/Nested")
    try directory(".Hidden")
    try index(".Hidden")
    try manager.createSymbolicLink(at: root.appendingPathComponent("Loose"),
                                   withDestinationURL: root.appendingPathComponent("Empty"))
    try manager.createSymbolicLink(at: root.appendingPathComponent("Empty.json"),
                                   withDestinationURL: root.appendingPathComponent("Loose.json"))
    do {
        _ = try PresetBundleFolder(root)
        preconditionFailure("Unexpected vendor in an incomplete folder")
    } catch PresetBundleFolder.FolderError.missingPair {}

    try index("Prusa")
    try directory("Prusa")
    let single = try PresetBundleFolder(root)
    precondition(single.id == root && single.indexes == [root.appendingPathComponent("Prusa.json")])
    for vendor in ["München 3D", "Creality"] {
        try directory(vendor)
        try index(vendor)
    }
    let multiple = try PresetBundleFolder(root)
    precondition(multiple.indexes.map(\.lastPathComponent) == ["Creality.json", "München 3D.json", "Prusa.json"])
}

try checkPresetFolders()
