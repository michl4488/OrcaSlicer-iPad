// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca integration, 2026-12-27. See ../AUTHORS.md.
import Foundation

/// Use the engine's assignment, not visibility or a second geometric bed test.
struct PlateInventory {
    private(set) var printable = 0
    private(set) var excluded = 0
    private(set) var elsewhere = 0
    private(set) var outside = 0
    let current: Int?
    let plates: Int

    init(current: Int?, plates: Int) {
        self.plates = plates
        self.current = current.flatMap { $0 >= 0 && $0 < plates ? $0 : nil }
    }

    mutating func record(plate: Int, included: Bool) {
        if plate < 0 || plate >= plates { outside += 1 }
        else if plate != current { elsewhere += 1 }
        else if included { printable += 1 }
        else { excluded += 1 }
    }

    func sliceBlocker(ready: Bool, busy: Bool, machine: Bool) -> String? {
        if busy { return "Wait for the current operation." }
        if !ready { return "The document or preset engine is not ready." }
        if !machine { return "Choose a printer in Prepare." }
        if current == nil { return "Choose a plate in Prepare." }
        if printable > 0 { return nil }
        if excluded > 0 { return "Enable printing for an instance in Objects." }
        if outside > 0 { return "Move an instance onto this plate in Prepare." }
        if elsewhere > 0 { return "Select a plate containing a printable instance." }
        return "Import a model to start."
    }
}

/// A request belongs to exactly one job. Reappearing tabs must not overwrite
/// an external file. A new explicit request can retry a failed load.
struct SlicePreviewKey: Hashable {
    let job: UInt64?
    let request: UUID?

    init(job: UInt64?, restore: SlicePreviewKey? = nil, explicitly: Bool = false) {
        self.job = job
        request = explicitly ? UUID() : (restore?.job == job ? restore?.request : nil)
    }

    func shouldLoad(after previous: Self?) -> Bool {
        job != nil && self != previous
    }
}

#if os(iOS)
import SwiftUI
import OrcaBridge

enum PlateWorkflowAction {
    case importModel, objects, prepare, sets, slice
    case preview(UInt64), export(UInt64)
}

extension AppEnvironment {
    var plateInventory: PlateInventory {
        var inventory = PlateInventory(current: document.currentPlate?.index, plates: document.plates.count)
        for object in document.scene?.objects ?? [] {
            for instance in object.instances {
                inventory.record(plate: instance.plate, included: instance.printable)
            }
        }
        return inventory
    }

    var plateWorkflowBusy: Bool {
        document.isBusy || presets.isSelecting || slicing.isSlicing || isBootstrapping
    }

    func workflowBlocker(_ inventory: PlateInventory) -> String? {
        inventory.sliceBlocker(ready: document.isReady && presets.isReady,
                               busy: plateWorkflowBusy, machine: presets.hasListedMachine)
    }
}

/// Route through RootView only after the sheet has closed, so Files, Objects
/// and Export do not compete for the same presentation.
struct PlateWorkflowView: View {
    @AppStorage(BedWarningDisplay.key) private var hideBedWarning = false
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    @State private var changing = false
    let route: (PlateWorkflowAction) -> Void

    private var document: DocumentStore { environment.document }
    private var presets: PresetStore { environment.presets }

    var body: some View {
        let inventory = environment.plateInventory
        let reason = environment.workflowBlocker(inventory)
        NavigationStack {
            List {
                model(inventory)
                profiles
                Section("Slice") {
                    if let reason { Text(reason) }
                    action("Slice plate", "scissors", .slice)
                        .disabled(reason != nil)
                        .accessibilityIdentifier("workflow.slicePlate")
                    if let failure = environment.slicing.lastFailure {
                        Text(failure.localizedDescription).foregroundStyle(.red)
                    }
                }
                if let outcome = environment.slicing.lastOutcome { review(outcome) }
                SessionRecoverySection()
            }
            .disabled(changing)
            .navigationTitle("Plate workflow")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }.disabled(changing)
                }
            }
        }
        .interactiveDismissDisabled(changing)
    }

    private func action(_ label: String, _ symbol: String, _ destination: PlateWorkflowAction) -> some View {
        Button {
            route(destination)
            dismiss()
        } label: {
            Label(label, systemImage: symbol).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
    }

    private func model(_ inventory: PlateInventory) -> some View {
        Section("Prepare") {
            if let current = document.currentPlate {
                Menu {
                    ForEach(document.plates) { plate in
                        Button {
                            guard !changing, !environment.plateWorkflowBusy, plate.id != current.id else { return }
                            changing = true
                            Task {
                                defer { changing = false }
                                await document.selectPlate(plate.id)
                            }
                        } label: {
                            Text("Plate \(plate.index + 1) · \(plate.name)")
                        }
                    }
                } label: {
                    LabeledContent("Active plate", value: "\(current.index + 1) · \(current.name)")
                        .frame(minHeight: 44)
                }
                .disabled(document.plates.count < 2)
                LabeledContent("Printable instances", value: String(inventory.printable))
                if inventory.excluded > 0 { LabeledContent("Excluded", value: String(inventory.excluded)) }
                if inventory.elsewhere > 0 { LabeledContent("On other plates", value: String(inventory.elsewhere)) }
                if inventory.outside > 0 {
                    Label("\(inventory.outside) outside all plates", systemImage: "exclamationmark.triangle")
                }
            }
            action("Import model…", "plus.square", .importModel).disabled(!document.isReady)
            action("Objects…", "square.stack.3d.up", .objects)
                .disabled(document.scene?.objects.isEmpty != false)
            action("Open Prepare", "cube", .prepare)
        }
        .disabled(environment.plateWorkflowBusy)
    }

    private var profiles: some View {
        Section("Profiles") {
            LabeledContent("Printer", value: presets.selection.machine)
            LabeledContent("Filament", value: presets.selection.filament)
            if presets.filamentCount > 1 {
                ForEach(presets.filamentSlots.indices, id: \.self) { index in
                    LabeledContent("Slot \(index + 1)", value: presets.filamentSlots[index].presetName)
                }
            }
            LabeledContent("Process", value: presets.selection.process)
            if let bed = presets.bedType {
                PlateTypeRow(state: bed) { value in
                    guard !changing, !environment.plateWorkflowBusy else { return }
                    changing = true
                    Task {
                        defer { changing = false }
                        await presets.setBedType(value)
                    }
                }
            }
            action("Preset sets…", "square.stack", .sets)
        }
        .disabled(!presets.isReady || environment.plateWorkflowBusy)
    }

    private func review(_ outcome: CompletedSlice) -> some View {
        let current = environment.canPrintPlate && environment.slicing.lastFailure == nil
        let blocker = environment.exportBlocker(for: outcome)
        return Section("Preview and export") {
            if !current {
                Text("The last result is not current. Slice again after checking the plate and settings.")
            } else {
                LabeledContent("Scope", value: outcome.plateIndex.map { "Plate \($0 + 1)" } ?? "All plates")
                LabeledContent("Estimated print time", value:
                    String(format: "%.1f min", outcome.result.timeEstimateSeconds / 60))
                LabeledContent("G-code", value: "\(outcome.result.gcodeBytes) bytes")
                SliceWarningsList(warnings: outcome.result.warnings, hideBedWarning: hideBedWarning)
                BedReviewButton(outcome: outcome).id(outcome.jobID)
                action("Show sliced layers", "square.3.layers.3d", .preview(outcome.jobID))
                    .accessibilityIdentifier("workflow.preview")
                if let blocker {
                    Label(blocker, systemImage: "exclamationmark.triangle")
                }
                action("Export G-code…", "square.and.arrow.up", .export(outcome.jobID))
                    .disabled(blocker != nil)
                    .accessibilityIdentifier("workflow.export")
                let checks = environment.plateChecks.forJob(outcome.jobID)
                if checks.plain {
                    Label("Saved .gcode matched this slice.", systemImage: "checkmark.circle")
                }
                if checks.archive {
                    Label("Saved .gcode.3mf matched this slice.", systemImage: "checkmark.circle")
                }
            }
        }
        .disabled(environment.plateWorkflowBusy)
    }
}
#endif
