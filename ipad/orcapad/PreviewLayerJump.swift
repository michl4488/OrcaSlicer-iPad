// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import Foundation

enum PreviewLayerJump {
    /// Segment window used by Metal. A stale cursor must never spill into the next layer.
    static func segments(first: [Int], total: Int, lower: Int, upper: Int, progress: Int) -> Range<Int>? {
        guard first.indices.contains(lower), first.indices.contains(upper), lower <= upper,
              first[lower] >= 0, first[upper] >= first[lower], progress >= 0 else { return nil }
        let limit = upper + 1 < first.count ? first[upper + 1] : total
        guard limit <= total, limit >= first[upper] else { return nil }
        let end = first[upper] + min(progress, limit - first[upper])
        return end > first[lower] ? first[lower]..<end : nil
    }

    /// Replay from the opposite edge when Play is pressed at the end.
    /// Once started, stop at the edge without crossing plate boundaries.
    static func frame(at current: Int, in layers: Range<Int>, reverse: Bool,
                      single: Bool, starting: Bool) -> ClosedRange<Int>? {
        guard layers.count > 1, layers.contains(current) else { return nil }
        let end = reverse ? layers.lowerBound : layers.upperBound - 1
        let start = reverse ? layers.upperBound - 1 : layers.lowerBound
        let index: Int
        if starting {
            index = current == end ? start : current
        } else {
            guard current != end else { return nil }
            index = current + (reverse ? -1 : 1)
        }
        return (single ? index : layers.lowerBound)...index
    }

    static func index(number: String, in layers: Range<Int>) -> Int? {
        guard let value = Int(number.trimmingCharacters(in: .whitespacesAndNewlines)),
              value > 0, layers.contains(value - 1) else { return nil }
        return value - 1
    }

    static func interval(from: String, through: String, in layers: Range<Int>) -> ClosedRange<Int>? {
        guard let lower = index(number: from, in: layers),
              let upper = index(number: through, in: layers), lower <= upper else { return nil }
        return lower...upper
    }

    /// Keep a full stack anchored at the first layer of the selected plate.
    static func step(_ delta: Int, lower: Int, upper: Int, in layers: Range<Int>) -> ClosedRange<Int>? {
        guard layers.contains(lower), layers.contains(upper), lower <= upper else { return nil }
        let offset = min(max(delta, layers.lowerBound - upper), layers.upperBound - 1 - upper)
        let end = upper + offset
        let start = lower == layers.lowerBound ? lower : max(layers.lowerBound, lower + offset)
        return start...end
    }

    static func relative(_ offset: Int, from current: Int, in layers: Range<Int>) -> Int? {
        guard layers.contains(current) else { return nil }
        let (index, overflow) = current.addingReportingOverflow(offset)
        return !overflow && layers.contains(index) ? index : nil
    }

    /// Keep a full window at either edge whenever enough layers exist.
    static func window(start: Int, count: Int, in layers: Range<Int>) -> ClosedRange<Int>? {
        guard !layers.isEmpty, count > 0 else { return nil }
        let width = min(count, layers.count)
        let lower = max(layers.lowerBound, min(start, layers.upperBound - width))
        return lower...(lower + (width - 1))
    }

    struct Stats {
        var seconds = 0.0
        var moves = 0
        var slowest: Int?
        var busiest: Int?
    }

    static func stats(in range: ClosedRange<Int>, read: (Int) -> (Float, Int)?) -> Stats? {
        var result = Stats()
        var slowest: Float = 0
        var most = 0
        for index in range {
            guard let (time, moves) = read(index), time.isFinite, time >= 0,
                  moves >= 0, moves <= Int.max - result.moves else { return nil }
            result.seconds += Double(time)
            result.moves += moves
            if time > slowest {
                slowest = time
                result.slowest = index
            }
            if moves > most {
                most = moves
                result.busiest = index
            }
        }
        return result
    }

    /// Walk engine layer estimates in print order, including sequential objects.
    static func elapsed(_ amount: Double, percent: Bool, in layers: Range<Int>,
                        time: (Int) -> Float?) -> Int? {
        guard amount.isFinite, amount >= 0, !layers.isEmpty, !percent || amount <= 100 else { return nil }
        var total = 0.0
        for index in layers {
            guard let value = time(index), value.isFinite, value >= 0 else { return nil }
            total += Double(value)
        }
        let target = percent ? total * (amount / 100) : amount * 60
        guard total > 0, target <= total else { return nil }
        if target == 0 { return layers.lowerBound }
        if target == total { return layers.upperBound - 1 }
        var elapsed = 0.0
        for index in layers {
            guard let value = time(index) else { return nil }
            elapsed += Double(value)
            if elapsed >= target { return index }
        }
        return nil
    }

    /// The order can restart in sequential prints. Compare displayed Z values
    /// in microns and keep the first occurrence on a tie, without sorting.
    static func nearest(_ z: Double, in layers: Range<Int>, lastMatch: Bool = false, height: (Int) -> Float?) -> Int? {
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
            if delta < distance || (lastMatch && delta == distance) {
                best = index
                distance = delta
                if delta == 0 && !lastMatch { return index }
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
    let showRange: (ClosedRange<Int>) -> Void
    @Environment(\.dismiss) private var dismiss
    private enum JumpMode: String, CaseIterable {
        case number = "Layer number"
        case height = "Height (mm)"
        case relative = "Relative layers"
        case minutes = "Elapsed minutes"
        case percent = "Estimated time (%)"
    }
    @State private var mode = JumpMode.number
    @State private var lastMatch = false
    @State private var stats: PreviewLayerJump.Stats?
    @State private var width = "5"
    @State private var input = ""
    @State private var first = ""
    @State private var last = ""

    private var layers: Range<Int> {
        let all = 0..<store.layerCount
        let section = store.sections.first { $0.layerRange.contains(store.upperLayer) }
        return section?.layerRange.clamped(to: all) ?? all
    }

    private var target: Int? {
        switch mode {
        case .number: return PreviewLayerJump.index(number: input, in: layers)
        case .height:
            guard let z = CalibrationNumber.parse(input) else { return nil }
            return PreviewLayerJump.nearest(z, in: layers, lastMatch: lastMatch) { store.layer(at: $0)?.z }
        case .relative:
            guard let offset = Int(input.trimmingCharacters(in: .whitespaces)) else { return nil }
            return PreviewLayerJump.relative(offset, from: store.upperLayer, in: layers)
        case .minutes, .percent:
            guard let value = CalibrationNumber.parse(input) else { return nil }
            return PreviewLayerJump.elapsed(value, percent: mode == .percent, in: layers) {
                store.layer(at: $0)?.timeSeconds
            }
        }
    }

    private func jump(_ index: Int) {
        guard layers.contains(index), store.layer(at: index) != nil else { return }
        store.setLayerRange(lower: max(layers.lowerBound, min(store.lowerLayer, index)), upper: index)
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
                        Picker("Jump by", selection: $mode) {
                            ForEach(JumpMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .onChange(of: mode) { input = "" }
                        if mode == .height { Toggle("Last match", isOn: $lastMatch) }
                        if mode == .minutes || mode == .percent {
                            Text("Uses estimated layer times on this plate, in print order.").font(.caption)
                        }
                        TextField(mode.rawValue, text: $input)
                            .keyboardType(mode == .relative ? .numbersAndPunctuation : .decimalPad)
                            .id(mode)
                            .onSubmit { if let destination { jump(destination) } }
                            .accessibilityIdentifier("preview.jumpInput")
                        if let destination {
                            Button("Go to \(label(destination))") { jump(destination) }
                                .frame(minHeight: 44)
                        } else if !input.isEmpty {
                            Text("No layer matches this value on the current plate.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    rangeSection(range)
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

    private func setDraft(_ range: ClosedRange<Int>) {
        first = String(range.lowerBound + 1)
        last = String(range.upperBound + 1)
        stats = nil
    }

    private func windowButtons(_ selected: ClosedRange<Int>, in range: Range<Int>) -> some View {
        HStack {
            Button("Previous group") {
                if let window = PreviewLayerJump.window(start: selected.lowerBound - selected.count,
                                                       count: selected.count, in: range) { setDraft(window) }
            }
            .disabled(selected.lowerBound == range.lowerBound)
            Spacer()
            Button("Next group") {
                if let window = PreviewLayerJump.window(start: selected.upperBound + 1,
                                                       count: selected.count, in: range) { setDraft(window) }
            }
            .disabled(selected.upperBound == range.upperBound - 1)
        }
        .buttonStyle(.borderless)
        .frame(minHeight: 44)
    }

    @ViewBuilder
    private func rangeSection(_ range: Range<Int>) -> some View {
        Section("Visible range") {
            rangeField("From layer", value: $first, hint: range.lowerBound + 1)
            rangeField("Through layer", value: $last, hint: range.upperBound)
            let selected = PreviewLayerJump.interval(from: first, through: last, in: range)
            Button("Use visible layers") {
                setDraft(max(range.lowerBound, store.lowerLayer)...store.upperLayer)
            }
            if let selected {
                windowButtons(selected, in: range)
                Button("Inspect range") {
                    stats = PreviewLayerJump.stats(in: selected) { index in
                        guard let layer = store.layer(at: index) else { return nil }
                        return (layer.timeSeconds, layer.segmentCount)
                    }
                }
                if let stats {
                    LabeledContent("Layers", value: String(selected.count))
                    LabeledContent("Moves", value: String(stats.moves))
                    LabeledContent("Estimated time", value: String(format: "%.2f min", stats.seconds / 60))
                    if let slowest = stats.slowest { shortcut("Longest time", slowest) }
                    if let busiest = stats.busiest { shortcut("Most moves", busiest) }
                }
            }
            Button("Show range") {
                if let selected {
                    showRange(selected)
                    dismiss()
                }
            }
            .disabled(selected == nil)
            .accessibilityIdentifier("preview.showRange")
            if !first.isEmpty && !last.isEmpty && selected == nil {
                Text("Use layers on this plate, from lowest to highest.")
                    .foregroundStyle(.secondary)
            }
            Button("Show whole plate") {
                showRange(range.lowerBound...(range.upperBound - 1))
                dismiss()
            }
            if store.oneLayerMode {
                Text("Showing a range or the whole plate turns off one-layer mode.")
                    .font(.footnote)
            }
        }
        .onChange(of: first) { stats = nil }
        .onChange(of: last) { stats = nil }
        Section("Around current layer") {
            rangeField("Number of layers", value: $width, hint: 5)
            let count = Int(width) ?? 0
            Button("Center range here") {
                guard count > 0, let window = PreviewLayerJump.window(
                    start: store.upperLayer - count / 2, count: count, in: range) else { return }
                setDraft(window)
            }
            .disabled(count < 1 || count > range.count)
        }
    }

    private func rangeField(_ title: String, value: Binding<String>, hint: Int) -> some View {
        LabeledContent(title) {
            TextField(String(hint), text: value)
                .multilineTextAlignment(.trailing)
                .keyboardType(.numberPad)
                .frame(minHeight: 44)
                .accessibilityLabel(title)
        }
    }

    private func shortcut(_ title: String, _ index: Int) -> some View {
        Button { jump(index) } label: {
            LabeledContent(title, value: label(index)).frame(minHeight: 44)
        }
    }
}
#endif
