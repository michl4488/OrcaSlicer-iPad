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
    // Foundation can enumerate /var through its canonical /private/var path.
    let expected = root.appendingPathComponent("Prusa.json").resolvingSymlinksInPath().path
    precondition(single.id == root && single.indexes.map { $0.resolvingSymlinksInPath().path } == [expected])
    for vendor in ["München 3D", "Creality"] {
        try directory(vendor)
        try index(vendor)
    }
    let multiple = try PresetBundleFolder(root)
    precondition(multiple.indexes.map(\.lastPathComponent) == ["Creality.json", "München 3D.json", "Prusa.json"])
    let url = single.indexes[0]
    func inspect(_ json: String) throws -> VendorReview {
        try Data(json.utf8).write(to: url)
        return try VendorReview(index: url, in: single)
    }
    let valid = """
    {"name":"My vendor","version":"1.0",
     "machine_model_list":[{"name":"Model","sub_path":"machine/Model.json"}],
     "machine_list":[{"name":"A","sub_path":"machine/A.json"}],
     "filament_list":[{"name":"B","sub_path":"B.json"}],
     "process_list":[{"name":"C","sub_path":"C.json"}]}
    """
    let absent = try inspect(valid)
    precondition(absent.missing == 4 && !absent.accepts(absent))
    try directory("Prusa/machine")
    for path in ["machine/Model", "machine/A", "B", "C"] { try index("Prusa/" + path) }
    let ready = try inspect(valid)
    precondition(ready.entries.map(\.group) == VendorReview.Group.allCases && ready.missing == 0)
    precondition(ready.name == "My vendor" && ready.version == "1.0" && ready.accepts(ready))
    let changed = try inspect(valid + " ")
    precondition(!ready.accepts(changed))
    try manager.removeItem(at: root.appendingPathComponent("Prusa/C.json"))
    let partial = try inspect(valid)
    precondition(!ready.accepts(partial) && partial.entries.filter(\.missing).map(\.name) == ["C"])
    for bad in ["{", "{}", "[]", #"{"machine_list":false}"#, #"{"process_list":[{}]}"#] {
        do { _ = try inspect(bad); preconditionFailure("Accepted invalid index") }
        catch VendorReview.Issue.invalid {} catch VendorReview.Issue.empty {}
    }
    try manager.createSymbolicLink(at: root.appendingPathComponent("Prusa/link"),
                                   withDestinationURL: root.appendingPathComponent("Prusa/machine"))
    for unsafe in ["../Loose.json", "/file", "machine//A.json", "link/A.json", "C.json"] {
        if unsafe == "C.json" {
            try manager.createSymbolicLink(at: root.appendingPathComponent("Prusa/C.json"),
                                           withDestinationURL: root.appendingPathComponent("Prusa/B.json"))
        }
        do {
            _ = try inspect(valid.replacingOccurrences(of: "machine/A.json", with: unsafe))
            preconditionFailure("Accepted unsafe path")
        } catch VendorReview.Issue.unsafe {}
    }
}

try checkPresetFolders()
