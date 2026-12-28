// SPDX-License-Identifier: AGPL-3.0-only
func checkBedFiles() throws {
    let fm = FileManager.default
    let support = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: support) }
    let old = "/old/container/Library/Application Support/"
    let options = BedArtPaths(["bed_custom_model": old + "orcapad-data/bed/file.stl",
                               "bed_custom_texture": old + "BedArt/id/my texture.svg"])
    precondition(options != BedArtPaths())
    for name in ["orcapad-data/bed/file.stl", "BedArt/id/my texture.svg", "BedArt/legacy.png"] {
        let local = support.appendingPathComponent(name)
        try fm.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: local)
        let found = try BedArtPaths.local(old + name, support: support)
        precondition(found.path == local.resolvingSymlinksInPath().path)
    }
    try fm.createSymbolicLink(at: support.appendingPathComponent("BedArt/link.png"),
                              withDestinationURL: support.appendingPathComponent("BedArt/legacy.png"))
    for name in ["/tmp/test.png", old + "BedArt/link.png", old + "BedArt/../BedArt/legacy.png",
                 old + "orcapad-data/user/default.json", old + "BedArt/missing.png", ""] {
        precondition((try? BedArtPaths.local(name, support: support)) == nil)
    }
}
try checkBedFiles()
