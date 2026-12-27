// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import Foundation

/// Prepare one absolute transform for the existing instance-set command.
enum RelativeTransform: String, Identifiable {
    case move = "Move by"
    case scale = "Scale by"
    var id: String { rawValue }

    enum Factor: String, CaseIterable {
        case percent = "Percent of current size"
        case inches = "Inches to millimetres (×25.4)"
        case millimetres = "Millimetres to inches (÷25.4)"

        func multiplier(_ percent: Double?) -> Double? {
            switch self {
            case .inches: return 25.4
            case .millimetres: return 1 / 25.4
            case .percent:
                guard let percent, percent.isFinite, percent > 0 else { return nil }
                return percent / 100
            }
        }
    }

    static func moved(_ origin: SIMD3<Double>, by delta: SIMD3<Double>, allowZ: Bool) -> SIMD3<Double>? {
        guard allowZ || delta.z == 0 else { return nil }
        let result = origin + delta
        guard result != origin,
              [result.x, result.y, result.z].allSatisfy({ Float($0).isFinite }) else { return nil }
        return result
    }

    static func scaled(_ current: SIMD3<Double>, by factor: Double) -> SIMD3<Double>? {
        guard factor.isFinite, factor > 0 else { return nil }
        let result = current * factor
        guard result != current,
              [result.x, result.y, result.z].allSatisfy({ (0.01...100).contains($0) }) else { return nil }
        return result
    }
}

#if os(iOS)
import SwiftUI
import OrcaBridge

struct RelativeTransformEditor: View {
    let kind: RelativeTransform
    let transform: InstanceTransform
    let meshSize: SIMD3<Float>
    let allowZ: Bool
    let apply: (InstanceTransform, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var x = ""
    @State private var y = ""
    @State private var z = ""
    @State private var percent = ""
    @State private var factor = RelativeTransform.Factor.percent

    private var origin: SIMD3<Double> {
        SIMD3(transform.offsetX, transform.offsetY, transform.offsetZ)
    }

    private func delta(_ text: String) -> Double? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : TransformEntry.value(text)
    }

    private var result: SIMD3<Double>? {
        switch kind {
        case .move:
            guard let dx = delta(x), let dy = delta(y), let dz = delta(z) else { return nil }
            return RelativeTransform.moved(origin, by: SIMD3(dx, dy, dz), allowZ: allowZ)
        case .scale:
            guard let ratio = factor.multiplier(TransformEntry.value(percent)) else { return nil }
            return RelativeTransform.scaled(transform.scale, by: ratio)
        }
    }

    private func commit() {
        guard let result else { return }
        var updated = transform
        switch kind {
        case .move:
            updated.offsetX = result.x
            updated.offsetY = result.y
            updated.offsetZ = result.z
        case .scale:
            updated.scaleX = result.x
            updated.scaleY = result.y
            updated.scaleZ = result.z
        }
        dismiss()
        apply(updated, kind == .move ? "Move" : "Scale")
    }

    var body: some View {
        NavigationStack {
            Form {
                if kind == .move {
                    Section {
                        number("X (mm)", text: $x)
                        number("Y (mm)", text: $y)
                        if allowZ { number("Z (mm)", text: $z) }
                    } footer: {
                        Text(allowZ ? "Blank axes stay unchanged." :
                             "Blank axes stay unchanged. Choose Keep floating to move along Z.")
                    }
                } else {
                    Section {
                        Picker("Scale by", selection: $factor) {
                            ForEach(RelativeTransform.Factor.allCases, id: \.self) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        .pickerStyle(.inline)
                        if factor == .percent { number("Size (%)", text: $percent) }
                    } footer: {
                        Text("All three axes change by the same factor. Existing proportions are preserved.")
                    }
                }
                Section(kind == .move ? "Position (mm)" : "Local size (mm)") {
                    let before = kind == .move ? origin : SIMD3<Double>(meshSize) * transform.scale
                    LabeledContent("Current", value: summary(before))
                    if let result {
                        let after = kind == .move ? result : SIMD3<Double>(meshSize) * result
                        LabeledContent("New", value: summary(after))
                    } else {
                        Text(kind == .move ? "Enter a nonzero offset." :
                            "Choose a different size that keeps each axis between 1% and 10,000% of its original scale.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(kind.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply", action: commit).disabled(result == nil)
                }
            }
        }
    }

    private func number(_ label: String, text: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField(kind == .move ? "0" : "100", text: text)
                .keyboardType(.numbersAndPunctuation)
                .multilineTextAlignment(.trailing)
                .accessibilityLabel(label)
                .frame(minHeight: 44)
        }
    }

    private func summary(_ vector: SIMD3<Double>) -> String {
        String(format: "X %.3f  Y %.3f  Z %.3f", vector.x, vector.y, vector.z)
    }
}
#endif
