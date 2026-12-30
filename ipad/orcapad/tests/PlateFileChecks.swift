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

func archiveReportChecks() {
    // Match the elements and field names emitted by the pinned 2.5.4 writer.
    let first = """
    <plate><metadata key="index" value="1"/><metadata key="printer_model_id" value="N2S"/>
    <metadata key="prediction" value="1183"/><metadata key="weight" value="3.568170"/>
    <metadata key="outside" value="false"/><filament id="1" type="PLA" used_g="3.57"/>
    <warning msg="bed_temperature_too_high_than_filament" level="3" error_code ="1000C001" /></plate>
    """
    let third = """
    <plate><metadata key="index" value="3"/><metadata key="outside" value="true"/>
    <warning msg="Unknown &amp; preserved" level="7" error_code="other"/></plate>
    """
    func read(_ body: String) -> [Int: ArchivePlateInfo] {
        ArchivePlateInfo.read(Data("<config>\(body)</config>".utf8))
    }
    let paired = """
    <plate><metadata key="index" value="2"/><metadata key="outside" value="false"/>
    <warning msg="not_support_traditional_timelapse" level="2" error_code ="10018003" />
    <warning msg="not_support_traditional_timelapse" level="3" error_code ="1000C003" /></plate>
    """
    let archive = read(third + paired + first)
    precondition(archive[1]?.timelapseCodes == [] && archive[3]?.timelapseCodes == [])
    precondition(archive[2]?.timelapseCodes == ["10018003", "1000C003"])
    precondition(archive[2]?.heading == "Review timelapse" && archive[2]?.needsReview == true)
    let mixed = paired.replacingOccurrences(of: "</plate>", with:
        "<warning msg=\"other\" level=\"7\" error_code=\"unknown\"/></plate>")
    precondition(read(mixed)[2]?.heading == "Warnings (3)" && read(mixed)[2]?.warnings.last?.message == "other")
    let wrong = paired.replacingOccurrences(of: "level=\"2\"", with: "level=\"3\"")
    precondition(read(wrong)[2]?.timelapseCodes == ["1000C003"])
    precondition(read(paired.replacingOccurrences(of: "not_support_traditional_timelapse", with: "other"))[2]?.timelapseCodes == [])
    precondition(read(paired.replacingOccurrences(of: "</plate>", with: "<other><warning/></other></plate>")).isEmpty)
    precondition(read(paired.replacingOccurrences(of: "</plate>", with:
        String(repeating: "<warning/>", count: 255) + "</plate>")).isEmpty)
    let report = read(third + first)
    precondition(report.count == 2 && report[2] == nil)
    precondition(report[1]?.machine == "N2S" && report[1]?.seconds == 1183 && report[1]?.grams == 3.56817)
    precondition(report[1]?.outside == false && report[1]?.needsReview == true)
    precondition(report[1]?.heading.contains("1000C001") == true && report[1]?.warnings.first?.level == "3")
    precondition(report[1]?.filaments.first?.type == "PLA" && report[1]?.filaments.first?.grams == "3.57")
    precondition(report[3]?.outside == true && report[3]?.warnings.first?.message == "Unknown & preserved")
    precondition(read(first + first).isEmpty)
    precondition(read(first + "<plate/>").isEmpty)
    precondition(read(third + "<warning/>").isEmpty)
    precondition(read(first + "<plate>").isEmpty)
    precondition(read(first.replacingOccurrences(of: "1183", with: "nan"))[1]?.seconds == nil)
    precondition(read("<plate><metadata key=\"index\" value=\"256\"/></plate>")[256]?.needsReview == true)
    precondition(ArchivePlateInfo.read(nil).isEmpty)
    precondition(ArchivePlateInfo.read(Data("<!DOCTYPE config><config>\(first)</config>".utf8)).isEmpty)
    print("Sliced 3MF report, warning isolation and malformed metadata checks passed.")
}
archiveReportChecks()
