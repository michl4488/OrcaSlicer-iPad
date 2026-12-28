// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. See ../AUTHORS.md.
import SwiftUI
import OrcaBridge

struct PaintChangeTarget: Identifiable {
    let id = UUID()
    let paint: PaintTarget
    let part: String
    let partCount: Int
    let slots: [EnginePresets.FilamentSlot]
    let config: Int
    let used: [Int32]
}

struct PaintChangeSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let target: PaintChangeTarget

    private enum Action: String, CaseIterable {
        case replace = "Replace", swap = "Swap", erase = "Erase"
    }

    @State private var action: Action = .replace
    @State private var source: Int32 = 1
    @State private var destination: Int32 = 2
    @State private var allParts = false
    @State private var saving = false
    @State private var message: String?

    private var document: DocumentStore { environment.document }
    private var color: Bool { target.paint.layer == .mmu }
    private var choices: [Int32] {
        if !color { return [1, 2] }
        return target.slots.prefix(PencilBrush.maxSlots).indices.map { Int32($0 + 1) }
    }
    private var sources: [Int32] {
        if !allParts { return target.used }
        return Array(Set(target.used + choices)).sorted()
    }
    private var current: Bool {
        target.paint.matches(document.paintTarget) && target.config == environment.presets.configRevision &&
            target.slots == environment.presets.filamentSlots
    }
    private var valid: Bool {
        guard current, !document.isBusy, !environment.presets.isSelecting,
              sources.contains(source) else { return false }
        if action == .erase { return true }
        guard choices.contains(destination), source != destination else { return false }
        return action != .swap || (choices.contains(source) && (allParts || target.used.contains(destination)))
    }

    private func title(_ state: Int32) -> String {
        if !color { return state == 1 ? "Enforcer" : "Blocker" }
        guard target.slots.indices.contains(Int(state) - 1) else { return "T\(state) · Missing filament" }
        return "T\(state) · \(target.slots[Int(state) - 1].presetName)"
    }

    private func picker(_ label: String, _ value: Binding<Int32>, _ values: [Int32]) -> some View {
        Picker(label, selection: value) {
            ForEach(values, id: \.self) { state in
                HStack {
                    if color, target.slots.indices.contains(Int(state) - 1) {
                        Circle().fill(Color(hex: target.slots[Int(state) - 1].colour) ?? .gray)
                            .frame(width: 16, height: 16)
                    }
                    Text(title(state))
                }.tag(state)
            }
        }.frame(minHeight: 44)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Layer", value: color ? "Color" : target.paint.layer.label)
                    LabeledContent("Part", value: target.part)
                    if target.partCount > 1 {
                        Toggle("All printable parts of this object", isOn: $allParts)
                    }
                } footer: {
                    Text("Linked instances share paint. Other objects and paint layers stay unchanged.")
                }
                Section {
                    Picker("Action", selection: $action) {
                        ForEach(Action.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    if sources.isEmpty {
                        Text("No painted areas on this part.")
                    } else {
                        picker("From", $source, sources)
                        if action != .erase {
                            picker(action == .swap ? "With" : "To", $destination, choices)
                        }
                        if !valid && current {
                            Text("Choose distinct states. Swap requires both paints and available filaments.")
                                .foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text(action == .swap ? "Exchange both states in a single pass." :
                         action == .erase ? "Remove only this paint. Unpainted areas use normal slicing settings." :
                         "Merge matching paint into the destination. Undo restores the original boundaries.")
                }
                if !current {
                    Text("Selection, settings or filament slots changed. Reopen Edit paint.")
                } else if let message {
                    Text(message).foregroundStyle(.orange)
                }
                if saving { ProgressView("Updating paint…") }
            }
            .disabled(saving)
            .interactiveDismissDisabled(saving)
            .navigationTitle("Edit paint")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action.rawValue, action: submit).disabled(!valid || saving)
                }
            }
            .onAppear {
                source = sources.contains(target.paint.state) ? target.paint.state : sources.first ?? 1
                destination = choices.first { $0 != source && target.used.contains($0) }
                    ?? choices.first { $0 != source } ?? 1
                if !choices.contains(destination) || destination == source { action = .erase }
            }
            .onChange(of: allParts) {
                if !sources.contains(source) { source = sources.first ?? 1 }
            }
        }
    }

    private func submit() {
        guard !saving, valid else { return }
        saving = true
        message = nil
        Task { @MainActor in
            defer { saving = false }
            guard valid else { return }
            if await document.changePaint(target.paint, allParts: allParts, from: source,
                                          to: action == .erase ? 0 : destination, swap: action == .swap) {
                dismiss()
            } else {
                message = "No paint was changed. Check the part and source paint."
            }
        }
    }
}
