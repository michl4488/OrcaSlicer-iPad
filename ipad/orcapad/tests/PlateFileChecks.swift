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

// Real report from the official 2.5.4 CLI. No model or print commands are needed.
func desktopPyramidChecks() throws {
    let source = URL(fileURLWithPath: "tests/DesktopPyramid.xml")
    let data = try Data(contentsOf: source)
    let expected: [ArchivePlateInfo.Warning] = [
        .fromBridge(code: "bed_temperature_too_high_than_filament", message: "1000C001", level: 2),
        .fromBridge(code: "not_support_traditional_timelapse", message: "10018003", level: 2),
        .fromBridge(code: "not_support_traditional_timelapse", message: "1000C003", level: 2)
    ]
    precondition(ArchivePlateInfo.matchesLocalReport(data, expected: expected))
    precondition(!ArchivePlateInfo.matchesLocalReport(nil, expected: []))
    precondition(!ArchivePlateInfo.matchesLocalReport(data, expected: Array(expected.dropFirst())))
    precondition(!ArchivePlateInfo.matchesLocalReport(data, expected: expected + [expected[0]]))
    let text = String(decoding: data, as: UTF8.self)
    // Desktop 2.5.4 imports warning msg and level but drops error_code.
    let withoutCodes = expected.reduce(text) { xml, warning in
        xml.replacingOccurrences(of: warning.code, with: "")
    }
    let reloaded = Data(withoutCodes.utf8)
    guard let legacy = ArchivePlateInfo.read(reloaded)[1] else { preconditionFailure("Missing plate") }
    precondition(legacy.needsReview && legacy.timelapseCodes.isEmpty)
    precondition(legacy.warnings.filter(\.explainsTimelapse).count == 2)
    precondition(legacy.warnings.filter(\.explainsBedTemperature).count == 1)
    precondition(!ArchivePlateInfo.matchesLocalReport(reloaded, expected: expected))
    let unknown = ArchivePlateInfo.Warning(code: "", message: "other", level: "3")
    precondition(!unknown.explainsBedTemperature && !unknown.explainsTimelapse)
    let wrong = ArchivePlateInfo.Warning(code: "other", message: expected[1].message, level: "2")
    precondition(!wrong.explainsTimelapse)
    let missing = text.replacingOccurrences(of: "error_code =\"1000C001\"", with: "")
    let partial = Data(missing.utf8)
    guard let mixed = ArchivePlateInfo.read(partial)[1] else { preconditionFailure("Missing plate") }
    precondition(mixed.warnings[0].code.isEmpty && mixed.warnings[0].explainsBedTemperature)
    precondition(mixed.timelapseCodes == ["10018003", "1000C003"])
    precondition(!ArchivePlateInfo.matchesLocalReport(partial, expected: expected))
    for (before, after) in [
        ("10018003", "1000C003"), ("1000C001", "1000C002"),
        ("level=\"3\"", "level=\"2\""), ("not_support_traditional_timelapse", "other"),
        ("outside\" value=\"false", "outside\" value=\"true"), ("outside", "missing"),
        ("index\" value=\"1", "index\" value=\"2"),
        ("</config>", "<plate><metadata key=\"index\" value=\"2\"/></plate></config>")
    ] {
        let changed = text.replacingOccurrences(of: before, with: after)
        precondition(changed != text && !ArchivePlateInfo.matchesLocalReport(Data(changed.utf8), expected: expected))
    }
    let empty = "<config><plate><metadata key=\"index\" value=\"1\"/><metadata key=\"outside\" value=\"false\"/></plate></config>"
    precondition(ArchivePlateInfo.matchesLocalReport(Data(empty.utf8), expected: []))
    precondition(!ArchivePlateInfo.matchesLocalReport(Data(empty.utf8), expected: expected))
    let plates = ArchivePlateInfo.read(data)
    guard plates.count == 1, let info = plates[1] else { preconditionFailure("Missing desktop plate") }
    precondition(info.needsReview && info.heading == "Warnings (3)" && info.outside == false)
    precondition(info.warnings.map(\.code) == ["1000C001", "10018003", "1000C003"])
    precondition(info.warnings.map(\.level) == ["3", "2", "3"])
    precondition(info.timelapseCodes == ["10018003", "1000C003"])
    precondition(info.machine == nil && info.nozzle == "0.4")
    precondition(info.seconds == 1039 && info.firstLayerSeconds == 399.412994)
    precondition(info.timelapse == .traditional && info.supports == false)
    precondition(info.grams == 1.71 && info.filaments.first?.type == "PLA")
    let original = String(decoding: data, as: UTF8.self)
    func edited(_ old: String, _ replacement: String) -> [Int: ArchivePlateInfo] {
        ArchivePlateInfo.read(Data(original.replacingOccurrences(of: old, with: replacement).utf8))
    }
    precondition(edited("399.412994", "inf")[1]?.firstLayerSeconds == nil)
    precondition(edited("index\" value=\"1", "index\" value=\"01").isEmpty)
    precondition(edited("support_used\" value=\"false", "support_used\" value=\"other")[1]?.supports == nil)
    for (value, label) in [("-1", "Not generated"), ("1", "Smooth"), ("7", "")] {
        let changed = edited("timelapse_type\" value=\"0", "timelapse_type\" value=\"\(value)")
        precondition((changed[1]?.timelapse?.title ?? "") == label)
        precondition(changed[1]?.warnings.count == 3 && changed[1]?.needsReview == true)
    }
}
try desktopPyramidChecks()
