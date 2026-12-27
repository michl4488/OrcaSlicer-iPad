// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import Foundation

struct ObjectQuery: Equatable {
    enum Location: String, CaseIterable {
        case all = "All plates", current = "Current plate", unassigned = "Outside plates"
    }
    enum Visibility: String, CaseIterable {
        case all = "All objects", visible = "Visible", hidden = "Hidden"
    }
    enum Status: String, CaseIterable {
        case all = "All instances", printable = "Printable", excluded = "Not printable", selected = "Selected"
    }
    enum Feature: String, CaseIterable {
        case all = "Any feature", parts = "Multiple parts", modifiers = "Modifiers",
             overrides = "Custom settings", heights = "Variable layer height"
    }
    enum Order: String, CaseIterable {
        case scene = "Scene order", name = "Name", triangles = "Most triangles", copies = "Most instances"
    }

    var text = ""
    var location = Location.all
    var visibility = Visibility.all
    var status = Status.all
    var feature = Feature.all
    var order = Order.scene

    var filtering: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            location != .all || visibility != .all || status != .all || feature != .all
    }

    func accepts(name: String, parts: [String], hidden: Bool) -> Bool {
        if visibility != .all && (visibility == .hidden) != hidden { return false }
        return text.split(whereSeparator: { $0.isWhitespace }).allSatisfy { term in
            let token = String(term)
            return name.localizedCaseInsensitiveContains(token) ||
                parts.contains { $0.localizedCaseInsensitiveContains(token) }
        }
    }

    func accepts(plate: Int, current: Int, printable: Bool, selected: Bool) -> Bool {
        if location == .current && (plate < 0 || plate != current) { return false }
        if location == .unassigned && plate >= 0 { return false }
        switch status {
        case .all: return true
        case .printable: return printable
        case .excluded: return !printable
        case .selected: return selected
        }
    }
}

#if os(iOS)
import SwiftUI
import OrcaBridge

struct ObjectMatch: Identifiable {
    let object: SceneObject
    let instances: [SceneInstance]
    var id: ObjectID { object.id }
    var triangles: Int { object.mesh.indices.count / 3 }
    var complete: Bool { instances.count == object.instances.count }
    var members: [InstanceSelection] {
        instances.map { InstanceSelection(objectID: object.id, instanceID: $0.id) }
    }
}

extension ObjectQuery {
    @MainActor
    func matches(_ document: DocumentStore) -> [ObjectMatch] {
        guard let scene = document.scene else { return [] }
        let selected = Set(document.selectedGroup.map(\.instanceID))
        let rows: [ObjectMatch] = scene.objects.compactMap { object in
            guard accepts(name: object.name,
                          parts: text.isEmpty ? [] : object.volumes.map { $0.name + " " + $0.role.label },
                          hidden: document.hiddenObjectIDs.contains(object.id)) else { return nil }
            switch feature {
            case .parts: guard object.modelParts.count > 1 else { return nil }
            case .modifiers: guard !object.nonPartVolumes.isEmpty else { return nil }
            case .overrides:
                guard object.overrideCount > 0 || object.volumes.contains(where: { $0.overrideCount > 0 }) else { return nil }
            case .heights: guard document.vlhObjectIDs.contains(object.id) else { return nil }
            case .all: break
            }
            let instances = object.instances.filter {
                accepts(plate: $0.plate, current: scene.currentPlate, printable: $0.printable,
                        selected: selected.contains($0.id))
            }
            guard !instances.isEmpty || (object.instances.isEmpty && location == .all && status == .all)
            else { return nil }
            return ObjectMatch(object: object, instances: instances)
        }
        switch order {
        case .scene: return rows
        case .name: return rows.sorted { $0.object.name.localizedStandardCompare($1.object.name) == .orderedAscending }
        case .copies: return rows.sorted { $0.instances.count > $1.instances.count }
        case .triangles: return rows.sorted { $0.triangles > $1.triangles }
        }
    }
}

struct ObjectBrowserFilters: View {
    @Binding var query: ObjectQuery
    let matches: [ObjectMatch]
    let total: Int
    let select: ([InstanceSelection]) -> Void

    var body: some View {
        let count = matches.reduce(0) { $0 + $1.instances.count }
        Section {
            HStack {
                Menu {
                    Picker("Plate", selection: $query.location) {
                        ForEach(ObjectQuery.Location.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Visibility", selection: $query.visibility) {
                        ForEach(ObjectQuery.Visibility.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Instances", selection: $query.status) {
                        ForEach(ObjectQuery.Status.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    Picker("Feature", selection: $query.feature) {
                        ForEach(ObjectQuery.Feature.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Label("Filter", systemImage: query.filtering ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
                }
                Spacer()
                Menu {
                    Picker("Sort", selection: $query.order) {
                        ForEach(ObjectQuery.Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } label: {
                    Label(query.order.rawValue, systemImage: "arrow.up.arrow.down")
                }
            }
            .frame(minHeight: 44)
            .buttonStyle(.borderless)
            if query.filtering || query.order != .scene {
                HStack {
                    Button("Select matches") { select(matches.flatMap(\.members)) }.disabled(count == 0)
                    Spacer()
                    Button("Reset") { query = ObjectQuery() }
                }
                .frame(minHeight: 44)
                .buttonStyle(.borderless)
            }
        } footer: {
            Text("\(matches.count) of \(total) objects · \(count) matching instances")
            if query.filtering {
                Text([query.location.rawValue, query.visibility.rawValue, query.status.rawValue,
                      query.feature.rawValue].joined(separator: " · "))
                Text("Hiding an object does not exclude it from slicing. Object edits affect all its instances.")
            }
        }
    }
}
#endif
