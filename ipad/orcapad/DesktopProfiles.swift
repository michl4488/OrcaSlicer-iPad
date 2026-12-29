// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. Review immutable snapshots before publishing through the desktop importer.
import Foundation

struct DesktopProfile: Decodable, Sendable, Identifiable {
    struct Key: Hashable, Sendable {
        let kind: Int
        let name: String
    }
    struct Issue: LocalizedError {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }
    enum Action: String, Sendable { case add = "Add", skip = "Skip", rename = "Rename", replace = "Replace" }
    struct Asset: Codable, Sendable {
        let index: Int
        let option, member: String
        let bytes: Int
    }
    struct Write: Codable, Sendable {
        let assets: [Asset]?
        let document: String
        let replace: Bool
    }

    enum CodingKeys: String, CodingKey { case kind, name, parent, document, assets, importIssue }
    let importIssue: String?
    let assets: [Asset]?
    let id = UUID()
    let kind: Int
    let name: String
    let parent: String
    let document: String
    var source = ""
    // File names are not unique across providers or export folders.
    var sourceID: UUID?
    var action: Action = .skip
    var newName = ""

    var key: Key { Key(kind: kind, name: name) }
    var destination: String { action == .rename ? newName.trimmingCharacters(in: .whitespacesAndNewlines) : name }
    var typeLabel: String { ["Printer", "Filament", "Process"][kind] }

    private var fields: [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(document.utf8)) as? [String: Any]
    }

    var machines: [String] { fields?["compatible_printers"] as? [String] ?? [] }
    var processes: [String] { fields?["compatible_prints"] as? [String] ?? [] }
    var externalArt: Bool {
        ["bed_custom_texture", "bed_custom_model"].contains { key in
            (fields?[key] as? String)?.isEmpty == false && !(assets ?? []).contains { $0.option == key }
        }
    }
    var customCode: Bool { fields?.keys.contains { $0.contains("gcode") && $0 != "gcode_flavor" } == true }

    /// The catalog maps every installed name to whether it may be replaced.
    static func plan(_ rows: [Self], catalog: [Key: Bool]) throws -> [Write] {
        let selected = rows.filter { $0.action != .skip }
        guard !selected.isEmpty else { throw Issue("Choose at least one profile.") }
        var targets = Set<Key>()
        var renamed = [Key: String]()
        var ambiguous = Set<Key>()
        for row in selected {
            if let issue = row.importIssue { throw Issue(row.name + " · " + issue) }
            let target = Key(kind: row.kind, name: row.destination)
            guard (0...2).contains(row.kind), !target.name.isEmpty, target.name.utf8.count <= 220,
                  !target.name.hasPrefix("."), !target.name.lowercased().hasSuffix(".json"),
                  target.name.rangeOfCharacter(from: CharacterSet(charactersIn: "<>[]:/\\|?*\"").union(.controlCharacters)) == nil
            else { throw Issue("Choose a valid name for \(row.name).") }
            if let assets = row.assets {
                guard row.kind == 0, Set(assets.map(\.option)).count == assets.count,
                      assets.allSatisfy({ ["bed_custom_texture", "bed_custom_model"].contains($0.option)
                          && $0.index >= 0 && $0.bytes > 0 }) else {
                    throw Issue("Invalid bed files for \(row.name).")
                }
            }
            guard targets.insert(target).inserted else { throw Issue("Duplicate destination: \(target.name)") }
            if row.action == .replace {
                guard catalog[target] == true else { throw Issue("Cannot replace \(target.name).") }
            } else if catalog[target] != nil {
                throw Issue("Already installed: \(target.name). Rename or skip this profile.")
            }
            if renamed.updateValue(target.name, forKey: row.key) != nil { ambiguous.insert(row.key) }
        }
        // An installed namesake must not silently replace a rejected parent in this package.
        var blockedParents = [UUID: Set<Key>]()
        var bySource = [UUID: [Key: [String]]]()
        for row in rows {
            guard let source = row.sourceID else { continue }
            if row.importIssue != nil { blockedParents[source, default: []].insert(row.key) }
            let destinations = row.action == .skip ? [] : [row.destination]
            bySource[source, default: [:]][row.key, default: []].append(contentsOf: destinations)
        }
        func reference(_ name: String, _ kind: Int, for row: Self) throws -> String {
            let key = Key(kind: kind, name: name)
            // Prefer references inside this archive. Two packages may each provide
            // a different "PLA" or "Standard" and be renamed in the same review.
            if let source = row.sourceID, let local = bySource[source]?[key] {
                guard local.count <= 1 else { throw Issue("Ambiguous dependency: \(name) in \(row.source)") }
                return local.first ?? name
            }
            guard !ambiguous.contains(key) else { throw Issue("Ambiguous dependency: \(name)") }
            return renamed[key] ?? name
        }

        var pending = selected
        var available = Set(catalog.keys).subtracting(targets)
        var writes = [Write]()
        while !pending.isEmpty {
            let before = pending.count
            var waiting = [Self]()
            for row in pending {
                if let source = row.sourceID,
                   blockedParents[source]?.contains(Key(kind: row.kind, name: row.parent)) == true {
                    throw Issue("Skip \(row.name). Its parent \(row.parent) uses an unsupported setting.")
                }
                let inheritsExisting = row.parent == row.name && catalog[row.key] != nil
                let parent = inheritsExisting ? row.parent : try reference(row.parent, row.kind, for: row)
                if !parent.isEmpty && !available.contains(Key(kind: row.kind, name: parent)) {
                    waiting.append(row)
                    continue
                }
                guard var values = row.fields else { throw Issue("Invalid JSON for \(row.name).") }
                if row.destination != row.name {
                    values["name"] = row.destination
                    let key = ["printer_settings_id", "filament_settings_id", "print_settings_id"][row.kind]
                    if values[key] is [String] { values[key] = [row.destination] }
                    else { values[key] = row.destination }
                }
                if parent != row.parent { values["inherits"] = parent }
                for (field, kind) in [("compatible_printers", 0), ("compatible_prints", 2),
                                      ("default_filament_profile", 1), ("default_print_profile", 2)] {
                    if let list = values[field] as? [String] {
                        values[field] = try list.map { try reference($0, kind, for: row) }
                    } else if let value = values[field] as? String {
                        values[field] = try reference(value, kind, for: row)
                    }
                }
                let data = try JSONSerialization.data(withJSONObject: values, options: [.sortedKeys])
                writes.append(Write(assets: row.assets, document: String(decoding: data, as: UTF8.self),
                                    replace: row.action == .replace))
                available.insert(Key(kind: row.kind, name: row.destination))
            }
            guard waiting.count < before else {
                throw Issue("Missing or cyclic parent: \(waiting[0].parent) for \(waiting[0].name).")
            }
            pending = waiting
        }
        return writes
    }
}

struct PrinterPackageSelection: Encodable, Sendable {
    let printer: String
    var filaments: Set<String>
    var processes: Set<String>
    var count: Int { 1 + filaments.count + processes.count }
}

#if os(iOS)
import SwiftUI
import OrcaBridge

struct PrinterPackageReview: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    private let filaments: [String]
    private let processes: [String]
    private let savedPrinter: Bool
    private let hasTexture: Bool
    private let hasModel: Bool
    @State private var choice: PrinterPackageSelection
    @State private var busy = false
    @State private var error: String?
    @State private var exported: URL?

    init(presets: PresetStore) {
        let printer = presets.selection.machine
        savedPrinter = presets.names(for: .machine).contains { $0.name == printer && $0.origin == .user }
        let options = presets.editedConfigs[.machine] ?? [:]
        hasTexture = options["bed_custom_texture"]?.isEmpty == false
        hasModel = options["bed_custom_model"]?.isEmpty == false
        func compatible(_ kind: PresetKind) -> [String] {
            presets.names(for: kind).filter { $0.origin == .user && $0.isCompatible }.map(\.name)
        }
        let materials = compatible(.filament)
        let settings = compatible(.process)
        filaments = materials
        processes = settings
        _choice = State(initialValue: PrinterPackageSelection(printer: printer,
            filaments: Set(materials), processes: Set(settings)))
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Printer") {
                    Text(choice.printer).font(.headline)
                    if hasTexture { Label("Bed texture", systemImage: "photo") }
                    if hasModel { Label("Bed model", systemImage: "cube") }
                    if !savedPrinter {
                        Text("Save the printer as a local user preset first.").foregroundStyle(.orange)
                    }
                }
                if let exported {
                    Section {
                        ShareLink(item: exported) {
                            Label("Share printer package", systemImage: "square.and.arrow.up")
                        }
                        Text("Saved to Files → Exports.").foregroundStyle(.secondary)
                    }
                } else if savedPrinter {
                    Section {
                        Text("Compatible saved user profiles are selected. Check custom G-code before sharing. The recipient needs the original system presets.")
                        if choice.count > 128 { Text("Select up to 128 profiles including the printer.").foregroundStyle(.orange) }
                        if let error { Text(error).foregroundStyle(.orange) }
                        if busy { ProgressView("Exporting package…") }
                    }
                    profiles("Filament", names: filaments, selected: $choice.filaments)
                    profiles("Process", names: processes, selected: $choice.processes)
                }
            }
            .disabled(busy)
            .navigationTitle("Printer package")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(exported == nil ? "Cancel" : "Done") { dismiss() }.disabled(busy)
                }
                if savedPrinter && exported == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Export") { Task { await save() } }
                            .disabled(busy || environment.document.isBusy || choice.count > 128)
                    }
                }
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private func profiles(_ title: String, names: [String], selected: Binding<Set<String>>) -> some View {
        Section {
            if names.isEmpty {
                Text("No compatible user profiles.").foregroundStyle(.secondary)
            } else {
                Button(selected.wrappedValue.isEmpty ? "Select All" : "Deselect All") {
                    selected.wrappedValue = selected.wrappedValue.isEmpty ? Set(names) : []
                }
                ForEach(names, id: \.self) { name in
                    Toggle(name, isOn: Binding(get: { selected.wrappedValue.contains(name) }, set: { enabled in
                        if enabled { selected.wrappedValue.insert(name) }
                        else { selected.wrappedValue.remove(name) }
                    })).frame(minHeight: 44)
                }
            }
        } header: { Text("\(title) · \(selected.wrappedValue.count) of \(names.count)") }
    }

    private func save() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let store = environment.presets
        error = await store.exportPrinterPackage(choice)
        if error == nil { exported = store.lastPrinterPackage }
    }
}

struct DesktopBatch: Identifiable, Sendable {
    let id = UUID()
    let beds: DesktopBedFiles
    var rows: [DesktopProfile]

    static func read(_ urls: [URL]) throws -> Self {
        guard (1...32).contains(urls.count) else { throw DesktopProfile.Issue("Choose up to 32 files.") }
        guard let beds = DesktopBedFiles() else { throw DesktopProfile.Issue("Cannot allocate profile review.") }
        var result = [DesktopProfile]()
        var remaining = 32 * 1024 * 1024
        for (index, url) in urls.enumerated() {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            var error: NSError?
            var snapshot: Result<Data, Error>?
            let limit = min(remaining, 16 * 1024 * 1024)
            NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &error) { file in
                snapshot = Result {
                    let info = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                    guard info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize,
                          size > 0, size <= limit else { throw DesktopProfile.Issue("Invalid or oversized file.") }
                    let input = try FileHandle(forReadingFrom: file)
                    defer { try? input.close() }
                    guard let bytes = try input.read(upToCount: size + 1), bytes.count == size else {
                        throw DesktopProfile.Issue("The file changed during download. Choose it again.")
                    }
                    return bytes
                }
            }
            if let error { throw error }
            guard let snapshot else { throw DesktopProfile.Issue("File unavailable in Files.") }
            let bytes = try snapshot.get()
            let text = try EnginePresets.desktopProfiles(bytes, archive: url.pathExtension.lowercased() != "json", beds: beds)
            remaining -= max(bytes.count, text.utf8.count)
            guard remaining >= 0 else { throw DesktopProfile.Issue("Select fewer profiles at once.") }
            var entries = try JSONDecoder().decode([DesktopProfile].self, from: Data(text.utf8))
            guard result.count + entries.count <= 128 else { throw DesktopProfile.Issue("Select up to 128 profiles.") }
            let sourceID = UUID()
            let prefix = urls.count == 1 ? "" : "\(index + 1) · "
            for i in entries.indices {
                entries[i].source = prefix + url.lastPathComponent
                entries[i].sourceID = sourceID
            }
            result += entries
        }
        return Self(beds: beds, rows: result)
    }
}

struct DesktopImportView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [DesktopProfile]
    @State private var confirming = false
    @State private var busy = false
    @State private var feedback: String?
    private let beds: DesktopBedFiles
    private let catalog: [DesktopProfile.Key: Bool]

    private var selectedSummary: String {
        let counts = rows.filter { $0.action != .skip }.reduce(into: [Int: Int]()) { $0[$1.kind, default: 0] += 1 }
        return "Printer: \(counts[0, default: 0]) · Filament: \(counts[1, default: 0]) · Process: \(counts[2, default: 0])"
    }

    init(batch: DesktopBatch, presets: PresetStore) {
        var installed = [DesktopProfile.Key: Bool]()
        for kind in PresetKind.allCases {
            for entry in presets.names(for: kind) {
                let key = DesktopProfile.Key(kind: Int(kind.rawValue), name: entry.name)
                installed[key] = installed[key] == nil && entry.origin == .user &&
                    entry.name != presets.selectedName(for: kind)
            }
        }
        beds = batch.beds
        catalog = installed
        let counts = Dictionary(grouping: batch.rows, by: \.key)
        var initial = batch.rows
        for index in initial.indices {
            let key = initial[index].key
            if initial[index].importIssue == nil && installed[key] == nil && counts[key]?.count == 1 {
                initial[index].action = .add
            }
        }
        _rows = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(selectedSummary).font(.subheadline.monospacedDigit())
                    Text("Only import profiles from trusted sources. Custom machine commands can affect exported G-code. Review the active profile before slicing.")
                    if let feedback { Text(feedback).foregroundStyle(.orange) }
                    if busy { ProgressView("Validating profiles…") }
                }
                ForEach($rows) { $row in
                    Section {
                        Text(row.name).font(.headline)
                        Text(row.source).font(.caption)
                        if !row.parent.isEmpty { LabeledContent("Inherits", value: row.parent) }
                        ForEach(row.assets ?? [], id: \.option) { asset in
                            VStack(alignment: .leading) {
                                Label(asset.option == "bed_custom_texture" ? "Bed texture" : "Bed model",
                                      systemImage: asset.option == "bed_custom_texture" ? "photo" : "cube")
                                Text(asset.member + " · " + ByteCountFormatter.string(
                                    fromByteCount: Int64(asset.bytes), countStyle: .file)).font(.caption)
                            }
                        }
                        if row.externalArt {
                            Text("External bed files were not embedded and will not be copied.").foregroundStyle(.orange)
                        }
                        if row.customCode { Label("Contains G-code settings", systemImage: "exclamationmark.triangle") }
                        if !row.machines.isEmpty {
                            Text("Compatible printers: " + row.machines.joined(separator: ", "))
                            if !row.machines.contains(environment.presets.selection.machine) {
                                Text("Current printer is not listed.").foregroundStyle(.orange)
                            }
                        }
                        if !row.processes.isEmpty {
                            Text("Compatible processes: " + row.processes.joined(separator: ", "))
                        }
                        if let replaceable = catalog[row.key] {
                            Text(replaceable ? "Local name conflict" : "Protected or selected profile")
                        }
                        if let issue = row.importIssue {
                            Label("Skipped · Unsupported setting", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(.orange)
                            Text(issue)
                        } else {
                            Picker("Action", selection: $row.action) {
                                Text("Skip").tag(DesktopProfile.Action.skip)
                                if catalog[row.key] == nil { Text("Add").tag(DesktopProfile.Action.add) }
                                Text("Rename").tag(DesktopProfile.Action.rename)
                                if catalog[row.key] == true { Text("Replace").tag(DesktopProfile.Action.replace) }
                            }
                        }
                        if row.action == .rename {
                            TextField("New profile name", text: $row.newName).autocorrectionDisabled()
                        }
                    } header: { Text(row.typeLabel) }
                }
            }
            .disabled(busy)
            .navigationTitle("Review desktop presets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Review…") { Task { await validate() } }
                        .disabled(busy || rows.allSatisfy { $0.action == .skip })
                }
            }
            .confirmationDialog("Import reviewed profiles?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Import \(rows.filter { $0.action != .skip }.count) profiles") {
                    Task { await apply() }
                }
            } message: {
                Text("\(selectedSummary)\nLocal profiles to replace: \(rows.filter { $0.action == .replace }.count). The active selection stays unchanged.")
            }
        }
        .interactiveDismissDisabled(busy)
    }

    private func validate() async {
        guard !busy else { return }
        busy = true
        feedback = nil
        let reviewed = rows
        let installed = catalog
        let result = await BackgroundWork.run(operation: "review profile dependencies") {
            try DesktopProfile.plan(reviewed, catalog: installed).count
        }
        busy = false
        switch result {
        case .success: confirming = true
        case .failure(let error): feedback = error.plainText
        }
    }

    private func apply() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        await environment.commitPendingEdits()
        let store = environment.presets
        guard store.isReady, !store.isSelecting, !store.isEngineBusy, !environment.document.isBusy,
              let engine = store.engineForSlicing,
              PresetKind.allCases.allSatisfy({ store.modifiedKeys(in: $0).isEmpty }) else {
            feedback = "Save preset edits and finish pending operations first."
            return
        }
        let reviewed = rows
        let installed = catalog
        let files = beds
        await store.withExclusiveSession {
            let result = await BackgroundWork.run(operation: "import desktop profiles") {
                let writes = try DesktopProfile.plan(reviewed, catalog: installed)
                let data = try JSONEncoder().encode(writes)
                try engine.importDesktopProfiles(String(decoding: data, as: UTF8.self), beds: files)
                return writes.count
            }
            switch result {
            case .success(let count):
                await store.reloadFromEngine()
                environment.status.report(.presets, "Imported \(count) desktop profiles.")
                dismiss()
            case .failure(let error): feedback = error.plainText
            }
        }
    }
}
#endif
