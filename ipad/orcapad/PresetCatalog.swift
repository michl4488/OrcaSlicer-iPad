// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import Foundation

/// Search labels only. Nozzle capabilities and compatibility come from the engine.
struct PresetQuery {
    private struct Term {
        let text: String
        let excluded: Bool
        var millimetres: Double?
    }

    private let terms: [Term]

    init(_ input: String) {
        // iPadOS may substitute smart quotes while the user is typing.
        var quoted = false
        var token = ""
        var words = [String]()
        for c in input.lowercased() {
            if c == "\"" || c == "“" || c == "”" || c == "„" {
                quoted.toggle()
            } else if c.isWhitespace && !quoted {
                if !token.isEmpty {
                    words.append(token)
                    token = ""
                }
            } else {
                token.append(c)
            }
        }
        if !token.isEmpty { words.append(token) }

        var parsed = [Term]()
        for word in words {
            let excluded = word.hasPrefix("-") && word.count > 1
            var text = excluded ? String(word.dropFirst()) : word
            if text == "mm", !excluded, let previous = parsed.last, previous.millimetres == nil,
               let value = Self.number(previous.text) {
                parsed[parsed.count - 1].millimetres = value
                continue
            }
            if text.contains(","), Self.number(text.replacingOccurrences(of: "mm", with: "")) != nil {
                text = text.replacingOccurrences(of: ",", with: ".")
            }
            let value = text.hasSuffix("mm") ? Self.number(String(text.dropLast(2))) : nil
            parsed.append(Term(text: text, excluded: excluded, millimetres: value))
        }
        terms = parsed
    }

    private static func number(_ text: String) -> Double? {
        guard !text.isEmpty, text.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }),
              let value = Double(text.replacingOccurrences(of: ",", with: ".")), value.isFinite else { return nil }
        return value
    }

    /// Match a complete numeric label, including forms such as 0.40mm or 0.4 nozzle.
    private static func contains(_ mm: Double, in name: String) -> Bool {
        name.split(whereSeparator: { $0.isWhitespace || "()[]/@+".contains($0) }).contains { word in
            var raw = word.lowercased()
            // Prusa high-flow printer labels include HF0.4 and HF0.6.
            if raw.hasPrefix("hf") { raw.removeFirst(2) }
            if raw.hasSuffix("mm") { raw.removeLast(2) }
            return number(raw) == mm
        }
    }

    func matches(name: String, vendor: String) -> Bool {
        terms.allSatisfy { term in
            let found: Bool
            if let mm = term.millimetres {
                found = Self.contains(mm, in: name)
            } else {
                found = name.localizedCaseInsensitiveContains(term.text)
                    || vendor.localizedCaseInsensitiveContains(term.text)
            }
            return found != term.excluded
        }
    }
}

/// Preserve the existing favorites JSON layout. A label alone is not an identity.
struct PresetKey: Codable, Hashable {
    let kind: Int32
    let origin: UInt8
    let vendor: String
    let name: String
}

enum PresetHistory {
    static let defaultsKey = "ipadOrca.recentPresets.v1"
    static let limit = 8

    static func read(_ data: Data) -> [PresetKey] {
        (try? JSONDecoder().decode([PresetKey].self, from: data)) ?? []
    }

    static func recording(_ key: PresetKey, in data: Data) -> Data {
        let old = read(data)
        let same = old.filter { $0.kind == key.kind && $0 != key }.prefix(limit - 1)
        let updated = [key] + Array(same) + old.filter { $0.kind != key.kind }
        return (try? JSONEncoder().encode(updated)) ?? data
    }

    static func matching<Entry>(_ data: Data, kind: Int32, in entries: [Entry],
                                key: (Entry) -> PresetKey) -> [Entry] {
        read(data).filter { $0.kind == kind }.compactMap { recent in
            entries.first { key($0) == recent }
        }
    }

    static func removing(_ key: PresetKey, in data: Data) -> Data {
        let existing = read(data)
        guard existing.contains(key) else { return data }
        return (try? JSONEncoder().encode(existing.filter { $0 != key })) ?? data
    }

    static func clearing(_ kind: Int32, in data: Data) -> Data {
        (try? JSONEncoder().encode(read(data).filter { $0.kind != kind })) ?? data
    }
}

/// References only. Resolve against installed, visible entries on every use.
struct SavedPresetSet: Codable, Equatable, Identifiable {
    let title: String
    let printer: PresetKey
    let filament: PresetKey
    let process: PresetKey
    var id: String { title.lowercased() }
    static let storageKey = "ipadOrca.presetSets.v1"

    static func label(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, value.count <= 64,
              value.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        return value
    }

    static func decode(_ data: Data) -> [Self]? {
        if data.isEmpty { return [] }
        guard let list = try? JSONDecoder().decode([Self].self, from: data),
              Set(list.map(\.id)).count == list.count,
              list.allSatisfy({ label($0.title) == $0.title }) else { return nil }
        return list
    }

    static func inserting(_ item: Self, in data: Data) -> Data? {
        guard var list = decode(data), label(item.title) == item.title,
              !list.contains(where: { $0.id == item.id }) else { return nil }
        list.insert(item, at: 0)
        return try? JSONEncoder().encode(list)
    }

    func removing(from data: Data) -> Data? {
        guard var list = Self.decode(data), let index = list.firstIndex(of: self) else { return nil }
        list.remove(at: index)
        return try? JSONEncoder().encode(list)
    }

    /// The bridge selects by name. A duplicate label cannot safely identify an origin.
    static func unique(_ name: String, among entries: [PresetKey]) -> PresetKey? {
        let matches = entries.lazy.filter { $0.name == name }.prefix(2)
        return matches.count == 1 ? matches.first : nil
    }

    func includes(_ query: PresetQuery) -> Bool {
        query.matches(name: [title, printer.name, filament.name, process.name].joined(separator: " "),
                      vendor: [printer.vendor, filament.vendor, process.vendor].joined(separator: " "))
    }
}

#if os(iOS)
import SwiftUI
import OrcaBridge

extension PresetKey {
    init(_ kind: PresetKind, _ entry: PresetEntry) {
        self.init(kind: kind.rawValue, origin: entry.origin.rawValue, vendor: entry.vendor, name: entry.name)
    }
}

extension PresetStore {
    /// Called only after an explicit selection and a successful engine readback.
    func rememberProfile(_ kind: PresetKind, name: String) {
        guard let entry = names(for: kind).first(where: { $0.name == name }),
              entry.origin == .system || entry.origin == .user else { return }
        let defaults = UserDefaults.standard
        let data = defaults.data(forKey: PresetHistory.defaultsKey) ?? Data()
        defaults.set(PresetHistory.recording(PresetKey(kind, entry), in: data),
                     forKey: PresetHistory.defaultsKey)
    }
}

extension PresetStore {
    fileprivate func listed(_ kind: PresetKind, name: String) -> PresetKey? {
        let candidates = names(for: kind).filter { $0.name == name }
        guard let entry = candidates.first, entry.origin == .system || entry.origin == .user,
              visibleEntries(for: kind).contains(where: { $0.name == name }) else { return nil }
        return SavedPresetSet.unique(name, among: candidates.map { PresetKey(kind, $0) })
    }

    fileprivate func captureSet(title: String) -> SavedPresetSet? {
        guard filamentCount == 1, filamentSlots.first?.presetName == selection.filament,
              let printer = listed(.machine, name: selection.machine),
              let filament = listed(.filament, name: selection.filament),
              let process = listed(.process, name: selection.process),
              filaments.contains(where: { $0.name == filament.name && $0.isCompatible }),
              processes.contains(where: { $0.name == process.name && $0.isCompatible }) else { return nil }
        return SavedPresetSet(title: title, printer: printer, filament: filament, process: process)
    }

    fileprivate func missingInSet(_ item: SavedPresetSet) -> [String] {
        var missing = [String]()
        if listed(.machine, name: item.printer.name) != item.printer { missing.append("printer") }
        if listed(.filament, name: item.filament.name) != item.filament { missing.append("filament") }
        if listed(.process, name: item.process.name) != item.process { missing.append("process") }
        return missing
    }
}

struct SavedPresetSetsView: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SavedPresetSet.storageKey) private var data = Data()
    @State private var draft = ""
    @State private var query = ""
    @State private var removing: SavedPresetSet?
    @State private var applying: SavedPresetSet?
    @State private var busy = false
    @State private var note: String?

    private var presets: PresetStore { environment.presets }

    private var blocked: String? {
        if !presets.isReady || presets.isSelecting || presets.isEngineBusy || environment.document.isBusy {
            return "Wait for the current operation to finish."
        }
        if presets.filamentCount != 1 { return "Preset sets require a single filament slot." }
        if PresetKind.allCases.contains(where: { !presets.modifiedKeys(in: $0).isEmpty }) {
            return "Save or discard edited presets before saving or applying a set."
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Printer", value: presets.selection.machine)
                    LabeledContent("Filament", value: presets.selection.filament)
                    LabeledContent("Process", value: presets.selection.process)
                    if let blocked { Text(blocked).foregroundStyle(.secondary) }
                    if let note { Text(note).accessibilityIdentifier("presets.setFeedback") }
                    if busy { ProgressView("Checking presets…") }
                } header: { Text("Current selection") }
                if let list = SavedPresetSet.decode(data) {
                    Section {
                        TextField("Set name", text: $draft)
                        Button("Save current selection") { perform(nil) }
                            .disabled(blocked != nil || SavedPresetSet.label(draft) == nil)
                    } footer: {
                        Text("Saves three profile references on this device. Edited settings, colors and plate type are not stored. Check the printer’s active plate after switching.")
                    }
                    Section("Saved sets") {
                        let filter = PresetQuery(query)
                        let matches = list.filter { $0.includes(filter) }
                        if matches.isEmpty { Text(list.isEmpty ? "No saved sets." : "No matching sets.") }
                        ForEach(matches) { item in
                            DisclosureGroup(item.title) { details(item) }
                        }
                    }
                } else {
                    Text("Cannot read saved sets. Existing data has been preserved.")
                }
            }
            .disabled(busy)
            .searchable(text: $query, prompt: "Set, vendor or profile")
            .navigationTitle("Preset sets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() }.disabled(busy) } }
            .alert("Apply preset set?", isPresented: Binding(
                get: { applying != nil }, set: { if !$0 { applying = nil } }
            ), presenting: applying) { item in
                Button("Cancel", role: .cancel) {}
                Button("Apply") { perform(item) }
            } message: { item in
                Text("Use \(item.printer.name), \(item.filament.name) and \(item.process.name)? This can change the plate and invalidate Preview.")
            }
            .alert("Remove saved set?", isPresented: Binding(
                get: { removing != nil }, set: { if !$0 { removing = nil } }
            ), presenting: removing) { item in
                Button("Cancel", role: .cancel) {}
                Button("Remove", role: .destructive) {
                    if let remaining = item.removing(from: data) {
                        data = remaining
                        note = "Set removed. Profiles are unchanged."
                    }
                }
            } message: { item in Text(item.title) }
        }
        .interactiveDismissDisabled(busy)
    }

    @ViewBuilder
    private func details(_ item: SavedPresetSet) -> some View {
        let missing = presets.missingInSet(item)
        LabeledContent("Printer", value: item.printer.name)
        LabeledContent("Filament", value: item.filament.name)
        LabeledContent("Process", value: item.process.name)
        if !missing.isEmpty {
            Text("Unavailable or ambiguous profiles: \(missing.joined(separator: ", ")). Check installed profiles and vendors.")
        }
        Button("Apply set…") { applying = item }
            .disabled(blocked != nil || !missing.isEmpty || presets.captureSet(title: item.title) == item)
        Button("Remove set…", role: .destructive) { removing = item }
    }

    private func perform(_ item: SavedPresetSet?) {
        guard !busy else { return }
        busy = true
        note = nil
        Task {
            defer { busy = false }
            await environment.commitPendingEdits()
            if let blocked { note = blocked; return }
            if let item {
                guard SavedPresetSet.decode(data)?.contains(item) == true, presets.missingInSet(item).isEmpty else {
                    note = "The set or installed profiles changed. Review the selection again."
                    return
                }
                let requested = PresetSelection(machine: item.printer.name, filament: item.filament.name,
                                                process: item.process.name)
                let accepted = await presets.select(kind: .machine, name: requested.machine, restoring: requested)
                guard accepted, presets.captureSet(title: item.title) == item else {
                    note = "Could not confirm the requested combination. Check the current selection before slicing."
                    return
                }
                note = "Applied \(item.title). Check the plate before slicing."
            } else {
                guard let title = SavedPresetSet.label(draft), let saved = presets.captureSet(title: title) else {
                    note = "Choose compatible, installed profiles with unique names."
                    return
                }
                guard let updated = SavedPresetSet.inserting(saved, in: data) else {
                    note = "Use a different set name. The existing sets are unchanged."
                    return
                }
                data = updated
                draft = ""
                query = ""
                note = "Saved \(title)."
            }
        }
    }
}
#endif
