// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import Foundation

/// Only scalar display settings and indices. A bookmark must never retain toolpath buffers.
struct PreviewPosition: Equatable {
    let identity: String
    let plate: Range<Int>?
    let visible: ClosedRange<Int>
    let single: Bool
    let previousLower: Int?
    let move: Int
    let scheme: String
    let hidden: Set<UInt8>
    let travel: Bool
    let seams: Bool
    let retractions: Bool
    let wipes: Bool
    let toolChanges: Bool

    func canRestore(identity current: String?, layers: Int, moves: Int) -> Bool {
        guard identity == current, layers > 0, move >= 0, move <= moves else { return false }
        let bounds = plate ?? (0..<layers)
        guard bounds.lowerBound >= 0, bounds.upperBound <= layers,
              bounds.contains(visible.lowerBound), bounds.contains(visible.upperBound),
              !single || visible.lowerBound == visible.upperBound else { return false }
        if let previousLower { return single && bounds.contains(previousLower) }
        return true
    }

    var summary: String {
        let start = visible.lowerBound + 1
        let end = visible.upperBound + 1
        let range = start == end ? "Layer \(end)" : "Layers \(start)–\(end)"
        return "\(range) · Move \(move) · \(scheme)"
    }

    static func hidingOthers(_ role: UInt8, among roles: [UInt8]) -> Set<UInt8>? {
        var hidden = Set(roles)
        guard hidden.remove(role) != nil else { return nil }
        return hidden
    }
}

struct PreviewBookmark: Identifiable {
    let id = UUID()
    var name: String
    var position: PreviewPosition

    static func edit(_ id: UUID, in marks: inout [PreviewBookmark], name: String,
                     replaceWith position: PreviewPosition? = nil) -> Bool {
        guard let i = marks.firstIndex(where: { $0.id == id }) else { return false }
        if let position {
            guard position.identity == marks[i].position.identity,
                  !marks.contains(where: { $0.id != id && $0.position == position }) else { return false }
            marks[i].position = position
        }
        marks[i].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return true
    }
}

#if os(iOS)
import SwiftUI
import OrcaBridge

extension GcodePreviewStore {
    func isolateRole(_ role: UInt8) {
        if let hidden = PreviewPosition.hidingOthers(role, among: roles.map(\.role)) {
            hiddenRoles = hidden
        }
    }

    func position(plate: Range<Int>?, previousLower: Int?) -> PreviewPosition? {
        guard let loadedIdentity, layer(at: upperLayer) != nil else { return nil }
        return PreviewPosition(
            identity: loadedIdentity, plate: plate, visible: lowerLayer...upperLayer,
            single: oneLayerMode, previousLower: oneLayerMode ? previousLower : nil,
            move: topLayerProgress, scheme: colorMode.rawValue, hidden: hiddenRoles,
            travel: showTravel, seams: showSeams, retractions: showRetractions,
            wipes: showWipes, toolChanges: showToolChanges
        )
    }

    func restorePosition(_ position: PreviewPosition) -> Bool {
        guard let layer = layer(at: position.visible.upperBound),
              position.canRestore(identity: loadedIdentity, layers: layerCount, moves: layer.segmentCount),
              let scheme = ToolpathColorMode(rawValue: position.scheme) else { return false }
        if let plate = position.plate, !sections.contains(where: { $0.layerRange == plate }) { return false }
        oneLayerMode = position.single
        setLayerRange(lower: position.visible.lowerBound, upper: position.visible.upperBound)
        // Changing the top layer resets progress. Apply the saved prefix last.
        setTopLayerProgress(position.move)
        colorMode = scheme
        hiddenRoles = position.hidden
        showTravel = position.travel
        showSeams = position.seams
        showRetractions = position.retractions
        showWipes = position.wipes
        showToolChanges = position.toolChanges
        return true
    }
}

struct PreviewBookmarksView: View {
    let current: PreviewPosition
    @Binding var bookmarks: [PreviewBookmark]
    let restore: (PreviewPosition) -> Bool
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var unavailable = false
    @State private var editing: PreviewBookmark?
    @State private var editName = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(current.summary).monospacedDigit()
                    TextField("Optional name", text: $name)
                        .onSubmit(save)
                    Button(action: save) {
                        Label("Add bookmark", systemImage: "bookmark.fill")
                            .frame(minHeight: 44)
                    }
                    .disabled(alreadySaved)
                    if alreadySaved { Text("This view is already saved.").foregroundStyle(.secondary) }
                } header: {
                    Text("Current position")
                } footer: {
                    Text("Bookmarks keep your layers, move and display filters until another preview loads or this session ends.")
                }
                if !bookmarks.isEmpty {
                    Section("Saved positions") {
                        ForEach(bookmarks) { mark in
                            HStack {
                                Button {
                                    if restore(mark.position) { dismiss() } else { unavailable = true }
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        if !mark.name.isEmpty { Text(mark.name).font(.headline) }
                                        Text(mark.position.summary).monospacedDigit()
                                    }
                                    .frame(minHeight: 44)
                                }
                                .buttonStyle(.borderless)
                                Spacer(minLength: 4)
                                Button {
                                    editName = mark.name
                                    editing = mark
                                } label: {
                                    Image(systemName: "pencil").frame(width: 44, height: 44)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Edit bookmark")
                            }
                        }
                        .onDelete { bookmarks.remove(atOffsets: $0) }
                        .onMove { source, destination in
                            bookmarks.move(fromOffsets: source, toOffset: destination)
                        }
                    }
                }
            }
            .navigationTitle("Bookmarks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { EditButton().disabled(bookmarks.isEmpty) }
            }
            .alert("Edit bookmark", isPresented: Binding(
                get: { editing != nil }, set: { if !$0 { editing = nil } }
            ), presenting: editing) { mark in
                TextField("Optional name", text: $editName)
                Button("Rename") { update(mark.id, replace: false) }
                Button("Replace with current view") { update(mark.id, replace: true) }
                    .disabled(alreadySaved)
                Button("Cancel", role: .cancel) {}
            } message: { mark in
                Text(mark.position.summary)
            }
            .alert("This position is unavailable in the current preview.", isPresented: $unavailable) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func update(_ id: UUID, replace: Bool) {
        var updated = bookmarks
        guard PreviewBookmark.edit(id, in: &updated, name: editName, replaceWith: replace ? current : nil)
        else {
            unavailable = true
            return
        }
        bookmarks = updated
    }

    private var alreadySaved: Bool { bookmarks.contains { $0.position == current } }

    private func save() {
        guard !alreadySaved else { return }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        bookmarks.append(PreviewBookmark(name: title, position: current))
        dismiss()
    }
}
#endif
