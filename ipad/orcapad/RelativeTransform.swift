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
        case longest = "Set longest side"
        case box = "Fit inside dimensions"
        case inches = "Inches to millimetres (×25.4)"
        case millimetres = "Millimetres to inches (÷25.4)"

        func multiplier(_ percent: Double?) -> Double? {
            switch self {
            case .longest, .box: return nil
            case .inches: return 25.4
            case .millimetres: return 1 / 25.4
            case .percent:
                guard let percent, percent.isFinite, percent > 0 else { return nil }
                return percent / 100
            }
        }
    }

    static func offsetMM(_ vector: SIMD3<Double>, inches: Bool, reverse: Bool) -> SIMD3<Double> {
        let scale = inches ? 25.4 : 1.0
        return vector * (reverse ? -scale : scale)
    }

    static func polar(distance: Double, degrees: Double) -> SIMD3<Double>? {
        guard distance.isFinite, distance > 0, degrees.isFinite else { return nil }
        let theta = degrees.truncatingRemainder(dividingBy: 360) * .pi / 180
        let dx = cos(theta), dy = sin(theta)
        return SIMD3(abs(dx) < 1e-14 ? 0 : dx * distance, abs(dy) < 1e-14 ? 0 : dy * distance, 0)
    }

    /// The dimensions are model-local, before rotation. Blank limits are unconstrained.
    static func fit(_ size: SIMD3<Double>, limits: [Double?], shrinkOnly: Bool) -> (ratio: Double, axis: Int)? {
        guard limits.count == 3 else { return nil }
        var best: (ratio: Double, axis: Int)?
        for i in 0..<3 {
            guard size[i].isFinite, size[i] >= 0 else { return nil }
            guard let limit = limits[i] else { continue }
            guard limit.isFinite, limit > 0 else { return nil }
            if size[i] == 0 { continue }
            let ratio = limit / size[i]
            if ratio < (best?.ratio ?? .infinity) { best = (ratio, i) }
        }
        guard let best, best.ratio > 0, !shrinkOnly || best.ratio < 1 else { return nil }
        return best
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

    @State private var polar = false
    @State private var reverse = false
    @State private var inches = false
    @State private var distance = ""
    @State private var bearing = ""
    @State private var longest = ""
    @State private var shrinkOnly = false

    private var unit: String { inches ? "in" : "mm" }
    private var mm: Double { inches ? 25.4 : 1 }
    private var localSize: SIMD3<Double> { SIMD3<Double>(meshSize) * transform.scale }

    private var offset: SIMD3<Double>? {
        let vector: SIMD3<Double>
        if polar {
            guard let length = TransformEntry.value(distance), let degrees = delta(bearing),
                  let xy = RelativeTransform.polar(distance: length, degrees: degrees) else { return nil }
            vector = xy
        } else {
            guard let dx = delta(x), let dy = delta(y), let dz = delta(z) else { return nil }
            vector = SIMD3(dx, dy, dz)
        }
        return RelativeTransform.offsetMM(vector, inches: inches, reverse: reverse)
    }

    private var fit: (ratio: Double, axis: Int)? {
        let limits: [Double?]
        if factor == .longest {
            guard let length = TransformEntry.value(longest) else { return nil }
            limits = Array(repeating: length * mm, count: 3)
        } else if factor == .box {
            limits = [x, y, z].map { text -> Double? in
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
                return (TransformEntry.value(text) ?? .nan) * mm
            }
        } else { return nil }
        return RelativeTransform.fit(localSize, limits: limits, shrinkOnly: shrinkOnly)
    }

    private var origin: SIMD3<Double> {
        SIMD3(transform.offsetX, transform.offsetY, transform.offsetZ)
    }

    private func delta(_ text: String) -> Double? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : TransformEntry.value(text)
    }

    private var result: SIMD3<Double>? {
        switch kind {
        case .move:
            guard let offset else { return nil }
            return RelativeTransform.moved(origin, by: offset, allowZ: allowZ)
        case .scale:
            guard let ratio = fit?.ratio ?? factor.multiplier(TransformEntry.value(percent)) else { return nil }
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
                if kind == .move { moveFields } else { scaleFields }
                Section(kind == .move ? "Position (mm)" : "Local size (mm)") {
                    let before = kind == .move ? origin : localSize
                    LabeledContent("Current", value: summary(before))
                    if let result {
                        let after = kind == .move ? result : SIMD3<Double>(meshSize) * result
                        LabeledContent("New", value: summary(after))
                        if let fit, kind == .scale {
                            LabeledContent("Limiting axis", value: ["X", "Y", "Z"][fit.axis])
                            LabeledContent("Size change", value: String(format: "%.3f%% of current", fit.ratio * 100))
                        }
                    } else {
                        Text(kind == .move ? "Enter a nonzero offset." :
                            shrinkOnly && (factor == .longest || factor == .box) ?
                            "Enter smaller positive dimensions or turn off Shrink only. Scale limits still apply." :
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

    private var units: some View {
        Picker("Input units", selection: $inches) {
            Text("mm").tag(false)
            Text("in").tag(true)
        }
        .pickerStyle(.segmented)
        .onChange(of: inches) {
            // Do not reinterpret a pending length as 25.4 times its original size.
            x = ""
            y = ""
            z = ""
            distance = ""
            longest = ""
        }
    }

    private var moveFields: some View {
        Section {
            Picker("Offset", selection: $polar) {
                Text("By axis").tag(false)
                Text("Distance and angle").tag(true)
            }
            units
            if polar {
                number("Distance (\(unit))", text: $distance)
                number("Angle (°)", text: $bearing)
            } else {
                number("X (\(unit))", text: $x)
                number("Y (\(unit))", text: $y)
                if allowZ { number("Z (\(unit))", text: $z) }
            }
            Toggle("Reverse direction", isOn: $reverse)
        } footer: {
            Text(polar ? "In the XY plane, 0° points along +X and 90° along +Y." :
                 allowZ ? "Blank axes stay unchanged." :
                 "Blank axes stay unchanged. Choose Keep floating to move along Z.")
        }
    }

    private var scaleFields: some View {
        Section {
            Picker("Scale by", selection: $factor) {
                ForEach(RelativeTransform.Factor.allCases, id: \.self) { option in
                    Text(option.rawValue).tag(option)
                }
            }
            if factor == .percent { number("Size (%)", text: $percent) }
            if factor == .longest || factor == .box {
                units
                if factor == .longest {
                    number("Longest side (\(unit))", text: $longest)
                } else {
                    number("Max X (\(unit))", text: $x)
                    number("Max Y (\(unit))", text: $y)
                    number("Max Z (\(unit))", text: $z)
                }
                Toggle("Shrink only", isOn: $shrinkOnly)
            }
        } footer: {
            Text(factor == .box || factor == .longest ?
                "Uses local size before rotation. Blank limits are ignored. Check the rotated model on the plate." :
                "All three axes change by the same factor. Existing proportions are preserved.")
        }
    }

    private func number(_ label: String, text: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField(kind == .move ? "0" : factor == .percent ? "100" : "—", text: text)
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
