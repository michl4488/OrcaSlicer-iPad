// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import Foundation

/// Metal draws a prefix of this layer. Position zero is before its first segment.
struct PreviewMoves {
    let first: Int
    let count: Int

    init?(first: Int, count: Int, total: Int) {
        guard first >= 0, first <= total, count > 0, count <= total - first else { return nil }
        self.first = first
        self.count = count
    }

    func position(_ text: String) -> Int? {
        guard let value = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              (0...count).contains(value) else { return nil }
        return value
    }

    func segment(at position: Int) -> Int? {
        guard (1...count).contains(position) else { return nil }
        return first + (position - 1)
    }

    /// Check only on request, without copying or indexing the whole toolpath.
    func seek(from position: Int, forward: Bool, matches: (Int) -> Bool) -> Int? {
        guard (0...count).contains(position) else { return nil }
        var cursor = position
        while forward ? cursor < count : cursor > 1 {
            cursor += forward ? 1 : -1
            if matches(first + (cursor - 1)) { return cursor }
        }
        return nil
    }
}

#if os(iOS)
import SwiftUI
import OrcaBridge

struct PreviewMovesView: View {
    private typealias Kind = ToolpathSegment.MoveType
    private let store: GcodePreviewStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String
    @State private var kind: Kind = .seam
    @State private var role: UInt8?
    @State private var message: String?

    init(store: GcodePreviewStore) {
        self.store = store
        _draft = State(initialValue: String(store.topLayerProgress))
    }

    private static let kinds: [Kind] = [
        .seam, .retract, .unretract, .travel, .wipe, .extrude,
        .toolChange, .colorChange, .pausePrint, .customGCode
    ]

    private func title(_ type: Kind) -> String {
        switch type {
        case .seam: return "Seam"
        case .retract: return "Retract"
        case .unretract: return "Unretract"
        case .travel: return "Travel"
        case .wipe: return "Wipe"
        case .extrude: return "Extrusion"
        case .toolChange: return "Tool change"
        case .colorChange: return "Color change"
        case .pausePrint: return "Pause"
        case .customGCode: return "Custom G-code"
        @unknown default: return "Unknown"
        }
    }

    private func hiddenByFilter(_ segment: ToolpathSegment) -> Bool {
        switch segment.moveType {
        case .seam: return !store.showSeams
        case .retract, .unretract: return !store.showRetractions
        case .toolChange, .colorChange, .pausePrint, .customGCode: return !store.showToolChanges
        case .wipe: return !store.showWipes
        case .travel: return !store.showTravel
        case .extrude: return store.hiddenRoles.contains(segment.role)
        @unknown default: return false
        }
    }

    private var moves: PreviewMoves? {
        guard let layer = store.layer(at: store.upperLayer), let path = store.toolpath else { return nil }
        return PreviewMoves(first: layer.firstSegment, count: layer.segmentCount, total: path.segments.count)
    }

    private func search(_ forward: Bool) {
        guard let moves, let cursor = moves.position(draft), let path = store.toolpath else { return }
        let match = moves.seek(from: cursor, forward: forward) { index in
            let segment = path.segments[index]
            return segment.moveType == kind && (kind != .extrude || role == nil || segment.role == role)
        }
        guard let match else {
            message = forward ? "No later match on this layer." : "No earlier match on this layer."
            return
        }
        draft = String(match)
    }

    private func apply() {
        guard let position = moves?.position(draft) else { return }
        store.setTopLayerProgress(position)
        dismiss()
    }

    var body: some View {
        NavigationStack {
            Form {
                if let moves {
                    let cursor = moves.position(draft)
                    Section("Layer \(store.upperLayer + 1) · Moves 0–\(moves.count)") {
                        HStack {
                            Button("Start") { draft = "0" }.frame(minHeight: 44)
                            TextField("Move", text: $draft)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.center)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit(apply)
                                .accessibilityIdentifier("preview.moveInput")
                            Button("End") { draft = String(moves.count) }.frame(minHeight: 44)
                        }
                        .buttonStyle(.borderless)
                        if cursor == nil {
                            Text("Enter a whole number in the range above.")
                        }
                    }
                    Section("Find on this layer") {
                        Picker("Move type", selection: $kind) {
                            ForEach(Self.kinds, id: \.self) { type in
                                Text(title(type)).tag(type)
                            }
                        }
                        if kind == .extrude {
                            Picker("Line type", selection: $role) {
                                Text("All").tag(nil as UInt8?)
                                ForEach(store.roles) { item in
                                    Text(ToolpathRole.name(item.role)).tag(Optional(item.role))
                                }
                            }
                        }
                        HStack {
                            Button("Previous") { search(false) }.frame(minHeight: 44)
                            Spacer()
                            Button("Next") { search(true) }.frame(minHeight: 44)
                        }
                        .buttonStyle(.borderless)
                        .disabled(cursor == nil)
                        if let message { Text(message).foregroundStyle(.secondary) }
                    }
                    if let cursor, let index = moves.segment(at: cursor), let path = store.toolpath {
                        details(path.segments[index])
                    } else if cursor == 0 {
                        Text("Start of layer, before the first move.")
                    }
                }
            }
            .navigationTitle("Jump to move")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Go", action: apply).disabled(moves?.position(draft) == nil)
                }
            }
            .onChange(of: draft) { message = nil }
            .onChange(of: kind) { message = nil }
            .onChange(of: role) { message = nil }
        }
    }

    private func details(_ segment: ToolpathSegment) -> some View {
        Section("Selected move") {
            LabeledContent("Move type", value: title(segment.moveType))
            LabeledContent("Tool", value: "T\(segment.extruder)")
            if segment.isExtrusion {
                LabeledContent("Line type", value: ToolpathRole.name(segment.role))
                LabeledContent("Line width", value: String(format: "%.3f mm", segment.width))
            }
            if !segment.isPoint {
                LabeledContent("Speed", value: String(format: "%.1f mm/s", segment.feedrate))
            }
            LabeledContent("End (mm)", value: String(format: "X %.3f  Y %.3f  Z %.3f",
                segment.end.x, segment.end.y, segment.end.z))
            if hiddenByFilter(segment) {
                Text("This move is hidden by the current preview filters. Go keeps those filters.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
#endif
