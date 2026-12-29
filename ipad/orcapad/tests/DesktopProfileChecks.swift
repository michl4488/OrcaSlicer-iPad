// SPDX-License-Identifier: AGPL-3.0-only
func testPlan() throws {
    typealias Row = DesktopProfile
    let system = Row.Key(kind: 0, name: "A1")
    let local = Row.Key(kind: 1, name: "Local")
    let installed = [system: false, local: true]
    func row(_ name: String, _ kind: Int, parent: String = "", action: Row.Action = .add,
             rename: String = "", art: Bool = false, package: UUID? = nil, issue: String? = nil) throws -> Row {
        let id = ["printer_settings_id", "filament_settings_id", "print_settings_id"][kind]
        var doc: [String: Any] = ["name": name, "inherits": parent, "version": "2.5.4", id: name]
        if kind == 1 {
            doc[id] = [name]
            doc["compatible_printers"] = ["Custom"]
        }
        if package != nil {
            if kind == 0 {
                doc["default_filament_profile"] = ["PLA"]
                doc["default_print_profile"] = "Standard"
            } else {
                doc["compatible_printers"] = ["Custom"]
                if kind == 1 { doc["compatible_prints"] = ["Standard"] }
            }
        }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: doc), as: UTF8.self)
        var info: [String: Any] = ["kind": kind, "name": name, "parent": parent, "document": json]
        if let issue { info["importIssue"] = issue }
        if art {
            info["assets"] = [["index": 2, "member": "bed/0/model.stl", "option": "bed_custom_model", "bytes": 84]]
        }
        var value = try JSONDecoder().decode(Row.self, from: JSONSerialization.data(withJSONObject: info))
        value.sourceID = package
        value.action = action
        value.newName = rename
        return value
    }
    func rejected(_ input: [Row]) {
        precondition((try? Row.plan(input, catalog: installed)) == nil)
    }

    let machine = try row("Custom", 0, parent: "A1", action: .rename, rename: "New A1", art: true)
    let child = try row("Child", 0, parent: "Custom")
    let filament = try row("Local", 1, action: .rename, rename: "PLA copy")
    var unsupported = try row("Curves", 2, issue: "Unsupported full overhang speed")
    rejected([unsupported, machine])
    unsupported.action = .rename
    unsupported.newName = "Copy"
    rejected([unsupported])
    unsupported.action = .skip
    let packageID = UUID()
    let blocked = try row("Local", 1, action: .skip, package: packageID, issue: "Unsupported speed")
    rejected([blocked, try row("Dependent", 1, parent: "Local", package: packageID)])
    let independent = try row("Independent", 1, parent: "Local", package: UUID())
    let separate = try Row.plan([blocked, independent], catalog: installed)
    precondition(separate.count == 1)
    let compatibleOnly = try Row.plan([unsupported, machine], catalog: installed)
    precondition(compatibleOnly.count == 1 && !compatibleOnly[0].document.contains("Curves"))
    let writes = try Row.plan([child, machine, filament], catalog: installed)
    let values = try writes.map { try JSONSerialization.jsonObject(with: Data($0.document.utf8)) as! [String: Any] }
    precondition(writes[0].assets?.first?.index == 2 && writes[2].assets == nil)
    rejected([try row("Bad", 1, art: true)])
    let skipped = try Row.plan([row("Skip", 0, action: .skip, art: true), filament], catalog: installed)
    precondition(skipped.count == 1 && skipped[0].assets == nil)
    precondition(values[0]["name"] as? String == "New A1")
    precondition(values[0]["inherits"] as? String == "A1")
    precondition(values[1]["compatible_printers"] as? [String] == ["New A1"])
    precondition(values[1]["filament_settings_id"] as? [String] == ["PLA copy"])
    precondition(values[2]["inherits"] as? String == "New A1")
    precondition(!writes.contains(where: { $0.replace }))
    let replace = try Row.plan([row("Local", 1, action: .replace), row("A1", 0, action: .skip)], catalog: installed)
    precondition(replace.count == 1 && replace[0].replace)
    let selection = PrinterPackageSelection(printer: "Custom", filaments: ["Red", "Blue"], processes: ["Fine"])
    let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(selection)) as! [String: Any]
    precondition(selection.count == 4 && encoded["printer"] as? String == "Custom")
    precondition(Set(encoded["filaments"] as! [String]) == ["Red", "Blue"])
    precondition(encoded["processes"] as? [String] == ["Fine"])

    var packages = [Row]()
    for label in ["A1", "MK4"] {
        let source = UUID()
        for (kind, name) in ["Custom", "PLA", "Standard"].enumerated() {
            var preset = try row(name, kind, action: .rename, rename: "\(label) \(name)", package: source)
            preset.source = "Printer.orca_printer"
            packages.append(preset)
        }
    }
    let published = try Row.plan(packages, catalog: installed)
    for (index, write) in published.enumerated() {
        let label = index < 3 ? "A1" : "MK4"
        let doc = try JSONSerialization.jsonObject(with: Data(write.document.utf8)) as! [String: Any]
        switch index % 3 {
        case 0:
            precondition(doc["default_filament_profile"] as? [String] == ["\(label) PLA"])
            precondition(doc["default_print_profile"] as? String == "\(label) Standard")
        case 1:
            precondition(doc["compatible_prints"] as? [String] == ["\(label) Standard"])
            precondition(doc["compatible_printers"] as? [String] == ["\(label) Custom"])
        default:
            precondition(doc["compatible_printers"] as? [String] == ["\(label) Custom"])
        }
    }
    rejected([child])
    rejected([machine, machine])
    rejected([try row("A1", 0, action: .replace)])
    rejected([try row("Local", 1)])
    rejected([try row("Unknown", 0, action: .replace)])
    rejected([try row("first", 2, parent: "second"), try row("second", 2, parent: "first")])
    rejected([machine, child, try row("Custom", 0, action: .rename, rename: "Another A1")])
    for name in ["", "..", "../escaped", "path\\name", "bad\nname", "name.JSON"] {
        rejected([try row("Bad", 1, action: .rename, rename: name)])
    }
}
try testPlan()
