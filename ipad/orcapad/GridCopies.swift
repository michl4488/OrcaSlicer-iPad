// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca. See ../AUTHORS.md.
import SwiftUI
import OrcaBridge

struct GridTarget: Identifiable {
    let id = UUID()
    let objectID: ObjectID
    let instanceID: InstanceID
    let revision: SceneRevision
    let plate: PlateID
    let config: Int
}

struct GridCopiesSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let target: GridTarget
    @State private var columns = 2
    @State private var rows = 2
    @State private var center = false
    @State private var left = false
    @State private var down = false
    @State private var gap = "5"
    @State private var rowGap = "5"
    @State private var linked = true
    @State private var saving = false
    @State private var failure: String?

    private var document: DocumentStore { environment.document }
    private var object: SceneObject? { document.scene?.object(id: target.objectID) }
    private var current: Bool {
        document.scene?.sceneRevision == target.revision && document.currentPlate?.id == target.plate &&
            environment.presets.configRevision == target.config
    }
    private var gaps: SIMD2<Double>? {
        guard let x = TransformEntry.value(gap, within: 0.1...1000),
              let y = TransformEntry.value(linked ? gap : rowGap, within: 0.1...1000) else { return nil }
        return SIMD2(x, y)
    }
    private var problem: String? {
        guard current, let object, let plate = document.currentPlate,
              let source = object.instances.first(where: { $0.id == target.instanceID }) else {
            return "The project or printer changed. Reopen Grid copies."
        }
        if plate.locked { return "Unlock this plate first." }
        if source.plate != plate.index || !source.printable { return "Select a printable instance on this plate." }
        if environment.presets.engineForSlicing == nil { return "Select a printer first." }
        if columns * rows < 2 { return "Increase the column or row count." }
        if object.instances.count + columns * rows - 1 > 1000 { return "This object would exceed 1000 instances." }
        if gaps == nil { return "Enter gaps from 0.1 to 1000 mm." }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Object", value: object?.name ?? "Unavailable")
                    if let index = object?.instances.firstIndex(where: { $0.id == target.instanceID }) {
                        LabeledContent("Source instance", value: String(index + 1))
                    }
                    schematic
                    LabeledContent("New linked instances", value: String(columns * rows - 1))
                    Stepper("Columns · \(columns)", value: $columns, in: 1...(100 / rows))
                    Stepper("Rows · \(rows)", value: $rows, in: 1...(100 / columns))
                } footer: {
                    Text("The blue cell is the original. All cells share object settings and paint. The diagram shows order only.")
                }
                Section("Placement") {
                    Picker("Position", selection: $center) {
                        Text("Keep original in place").tag(false)
                        Text("Center grid on plate").tag(true)
                    }
                    if !center {
                        if columns > 1 { Toggle("Extend left (−X)", isOn: $left) }
                        if rows > 1 { Toggle("Extend toward front (−Y)", isOn: $down) }
                    }
                    Toggle("Equal gaps", isOn: $linked)
                    gapField(linked ? "Gap (mm)" : "X gap (mm)", text: $gap)
                    if !linked { gapField("Y gap (mm)", text: $rowGap) }
                }
                Section {
                    if let warning = problem ?? failure {
                        Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    }
                    if saving { ProgressView("Checking placement…") }
                } footer: {
                    Text("Gaps use the transformed part bounds. The engine checks plate edges, exclusion zones and other parts. Allow extra space for brims, supports and sequential printing. Undo restores the whole grid in one step.")
                }
            }
            .disabled(saving)
            .navigationTitle("Grid copies")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(saving)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply", action: apply)
                        .disabled(saving || document.isBusy || problem != nil)
                        .accessibilityIdentifier("plate.applyGrid")
                }
            }
        }
    }

    private func gapField(_ title: String, text: Binding<String>) -> some View {
        LabeledContent(title) {
            TextField(title, text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(minHeight: 44)
        }
    }

    private var schematic: some View {
        Canvas { context, size in
            let side = min(size.width / CGFloat(columns), size.height / CGFloat(rows), 32)
            let x0 = (size.width - side * CGFloat(columns)) / 2
            let y0 = (size.height - side * CGFloat(rows)) / 2
            for y in 0..<rows {
                for x in 0..<columns {
                    let source = x == (left && !center ? columns - 1 : 0) &&
                        y == (down && !center ? 0 : rows - 1)
                    let cell = CGRect(x: x0 + side * CGFloat(x), y: y0 + side * CGFloat(y),
                                      width: side, height: side)
                    let path = Path(roundedRect: cell.insetBy(dx: side * 0.08, dy: side * 0.08),
                                    cornerRadius: side * 0.12)
                    context.fill(path, with: .color(source ? Color.blue : Color.gray.opacity(0.35)))
                }
            }
        }
        .frame(height: 124)
        .accessibilityLabel("Grid with \(columns) columns and \(rows) rows")
    }

    private func apply() {
        guard !saving, problem == nil, let gaps, let presets = environment.presets.engineForSlicing else { return }
        saving = true
        failure = nil
        let x = !center && left ? -columns : columns
        let y = !center && down ? -rows : rows
        Task { @MainActor in
            defer { saving = false }
            guard current else { return }
            failure = await document.gridCopies(target, columns: x, rows: y, gaps: gaps,
                                                center: center, presets: presets)
            if failure == nil { dismiss() }
        }
    }
}
