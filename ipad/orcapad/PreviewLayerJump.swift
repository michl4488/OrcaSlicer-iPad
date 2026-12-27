// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import Foundation

enum PreviewLayerJump {
    static func index(number: String, in layers: Range<Int>) -> Int? {
        guard let value = Int(number.trimmingCharacters(in: .whitespacesAndNewlines)),
              value > 0, layers.contains(value - 1) else { return nil }
        return value - 1
    }

    /// The order can restart in sequential prints. Compare displayed Z values
    /// in microns and keep the first occurrence on a tie, without sorting.
    static func nearest(_ z: Double, in layers: Range<Int>, height: (Int) -> Float?) -> Int? {
        guard z.isFinite, z >= 0 else { return nil }
        let target = (z * 1000).rounded()
        var best: Int?
        var distance = Double.infinity
        var low = Double.infinity
        var high = -Double.infinity
        for index in layers {
            guard let value = height(index), value.isFinite, value >= 0 else { continue }
            let microns = (Double(value) * 1000).rounded()
            let delta = abs(microns - target)
            if delta < distance {
                best = index
                distance = delta
                if delta == 0 { return index }
            }
            low = min(low, microns)
            high = max(high, microns)
        }
        guard target >= low, target <= high else { return nil }
        return best
    }
}

#if os(iOS)
import SwiftUI
import OrcaBridge

struct PreviewLayerJumpView: View {
    let store: GcodePreviewStore
    @Environment(\.dismiss) private var dismiss
    @State private var byHeight = false
    @State private var input = ""

    private var layers: Range<Int> {
        let all = 0..<store.layerCount
        let section = store.sections.first { $0.layerRange.contains(store.upperLayer) }
        return section?.layerRange.clamped(to: all) ?? all
    }

    private var target: Int? {
        guard byHeight else { return PreviewLayerJump.index(number: input, in: layers) }
        guard let z = CalibrationNumber.parse(input) else { return nil }
        return PreviewLayerJump.nearest(z, in: layers) { store.layer(at: $0)?.z }
    }

    private func jump(_ index: Int) {
        guard layers.contains(index), store.layer(at: index) != nil else { return }
        store.setLayerRange(lower: min(store.lowerLayer, index), upper: index)
        dismiss()
    }

    private func label(_ index: Int) -> String {
        guard let layer = store.layer(at: index) else { return "Unavailable" }
        return String(format: "Layer %d · Z %.3f mm", index + 1, layer.z)
    }

    var body: some View {
        let range = layers
        let destination = target
        NavigationStack {
            Form {
                if !range.isEmpty {
                    Section("Current plate · Layers \(range.lowerBound + 1)–\(range.upperBound)") {
                        LabeledContent("Current", value: label(store.upperLayer))
                        Picker("Jump by", selection: $byHeight) {
                            Text("Layer number").tag(false)
                            Text("Height (mm)").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: byHeight) { input = "" }
                        TextField(byHeight ? "Z height in mm" : "Layer number", text: $input)
                            .keyboardType(byHeight ? .decimalPad : .numberPad)
                            .id(byHeight)
                            .onSubmit { if let destination { jump(destination) } }
                            .accessibilityIdentifier("preview.jumpInput")
                        if let destination {
                            Button("Go to \(label(destination))") { jump(destination) }
                                .frame(minHeight: 44)
                        } else if !input.isEmpty {
                            Text(byHeight ? "Enter a height within this plate’s layer range."
                                          : "Enter a layer number in the range above.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Section("Quick navigation") {
                        shortcut("First", range.lowerBound)
                        shortcut("Middle", range.lowerBound + (range.count - 1) / 2)
                        shortcut("Last", range.upperBound - 1)
                    }
                }
            }
            .navigationTitle("Jump to layer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    private func shortcut(_ title: String, _ index: Int) -> some View {
        Button { jump(index) } label: {
            LabeledContent(title, value: label(index)).frame(minHeight: 44)
        }
    }
}
#endif
