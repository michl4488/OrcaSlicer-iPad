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
        case exact = "Set local dimensions"
        case feature = "Match a measured length"
        case inches = "Inches to millimetres (×25.4)"
        case millimetres = "Millimetres to inches (÷25.4)"

        func multiplier(_ percent: Double?) -> Double? {
            switch self {
            case .longest, .box, .exact, .feature: return nil
            case .inches: return 25.4
            case .millimetres: return 1 / 25.4
            case .percent:
                guard let percent, percent.isFinite, percent > 0 else { return nil }
                return percent / 100
            }
        }
    }

    enum Placement: String, CaseIterable {
        case axis = "By axis", polar = "Distance and angle", grid = "Snap to grid"
        case register = "Move point to point"
    }

    enum Snap: String, CaseIterable {
        case nearest = "Nearest", lower = "At or below", upper = "At or above"
    }

    /// The grid is expressed in the same display coordinates as the Move panel.
    /// A blank pitch leaves that axis alone, even for an off-grid instance.
    static func snap(_ origin: SIMD3<Double>, pitch: [Double?], anchor: SIMD3<Double>,
                     direction: Snap, allowZ: Bool) -> SIMD3<Double>? {
        guard pitch.count == 3, allowZ || pitch[2] == nil else { return nil }
        var result = origin
        for axis in 0..<3 {
            guard let step = pitch[axis] else { continue }
            guard step.isFinite, step > 0 else { return nil }
            let coordinate = (origin[axis] - anchor[axis]) / step
            guard coordinate.isFinite, abs(coordinate) < 1e12 else { return nil }
            if abs(coordinate - coordinate.rounded()) <= max(1e-12, 4 * coordinate.ulp) { continue }
            let index: Double
            switch direction {
            case .nearest: index = coordinate.rounded()
            case .lower: index = floor(coordinate)
            case .upper: index = ceil(coordinate)
            }
            result[axis] = anchor[axis] + step * index
        }
        return moved(origin, by: result - origin, allowZ: allowZ)
    }

    /// Only complete coordinate pairs contribute to the translation.
    static func registration(from source: [Double?], to target: [Double?], allowZ: Bool) -> SIMD3<Double>? {
        guard source.count == 3, target.count == 3 else { return nil }
        var offset = SIMD3<Double>.zero
        for axis in 0..<3 {
            if source[axis] == nil && target[axis] == nil { continue }
            guard axis != 2 || allowZ, let a = source[axis], let b = target[axis],
                  (b - a).isFinite else { return nil }
            offset[axis] = b - a
        }
        return offset == .zero ? nil : offset
    }

    /// Correct a measured feature without changing any printer or filament settings.
    static func correction(measured: Double?, target: Double?) -> Double? {
        guard let measured, let target, measured.isFinite, target.isFinite, measured > 0, target > 0,
              (target / measured).isFinite, target / measured > 0 else { return nil }
        return target / measured
    }

    /// Update several local dimensions in one transform. Never apply a partial edit.
    static func resized(_ current: SIMD3<Double>, mesh: SIMD3<Double>,
                        targets: [Double?]) -> SIMD3<Double>? {
        guard targets.count == 3 else { return nil }
        var next = current
        for axis in 0..<3 {
            guard let target = targets[axis] else { continue }
            guard target.isFinite, target > 0, mesh[axis].isFinite, mesh[axis] > 0 else { return nil }
            next[axis] = target / mesh[axis]
        }
        guard next != current, (0..<3).allSatisfy({ (0.01...100).contains(next[$0]) }) else { return nil }
        return next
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

/// Distances supplied by OrcaPad's MeasureContext are in the unscaled mesh.
/// A nonuniform transform can turn circles into ellipses and change nearest
/// points. Only a picked edge still has two unambiguous endpoints in that case.
struct MeasureReference: Equatable, Identifiable {
    let title: String
    let millimetres: Double
    var id: String { title }

    init?(_ title: String, length: Double) {
        guard length.isFinite, length > 0 else { return nil }
        self.title = title
        millimetres = length
    }

    static func edge(_ title: String, vector: SIMD3<Double>) -> Self? {
        Self(title, length: hypot(hypot(vector.x, vector.y), vector.z))
    }

    func target(_ value: Double, inches: Bool, scale: SIMD3<Double>) -> SIMD3<Double>? {
        let mm = inches ? value * 25.4 : value
        guard let factor = RelativeTransform.correction(measured: millimetres, target: mm) else { return nil }
        return RelativeTransform.scaled(scale, by: factor)
    }
}

#if os(iOS)
import SwiftUI
import OrcaBridge
import simd

/// Snapshot the measured instance rather than borrowing the current selection.
struct MeasureTarget: Identifiable {
    let id: UUID
    let revision: SceneRevision
    let objectID: ObjectID
    let instanceID: InstanceID
    let name: String
    let transform: InstanceTransform
    let size: SIMD3<Double>
    let references: [MeasureReference]

    @MainActor
    func matches(_ document: DocumentStore) -> Bool {
        guard let scene = document.scene else { return false }
        return scene.sceneRevision == revision && document.measureSession == id &&
            document.measureObjectID == objectID && document.measureInstanceID == instanceID &&
            scene.instance(objectID: objectID, instanceID: instanceID)?.transform == transform &&
            !document.hiddenObjectIDs.contains(objectID) && !document.isBusy && !document.measurePicking
    }
}

extension DocumentStore {
    var measuredInstance: SceneInstance? {
        guard let measureObjectID, let measureInstanceID else { return nil }
        return scene?.instance(objectID: measureObjectID, instanceID: measureInstanceID)
    }

    var measurementScale: Double? {
        guard let transform = measuredInstance?.transform, transform.isUniformlyScaled else { return nil }
        return transform.scaleX
    }

    var measureTarget: MeasureTarget? {
        guard let scene, let measureObjectID, let object = scene.object(id: measureObjectID),
              let instance = measuredInstance, let index = object.instances.firstIndex(where: { $0.id == instance.id })
        else { return nil }
        var references = [MeasureReference]()
        if let result = measureResult, result.hasDistance, let scale = measurementScale,
           let ref = MeasureReference("Measured distance", length: result.distance * scale) {
            references.append(ref)
        }
        for (slot, feature) in measureFeatures.enumerated() {
            guard let feature else { continue }
            let label = slot == 0 ? "A" : "B"
            if feature.kind == .edge {
                let v = instance.matrix * SIMD4<Double>(feature.pointB - feature.pointA, 0)
                if let ref = MeasureReference.edge("Edge " + label, vector: SIMD3(v.x, v.y, v.z)) {
                    references.append(ref)
                }
            } else if feature.kind == .circle, let scale = measurementScale,
                      let ref = MeasureReference("Diameter " + label, length: feature.radius * 2 * scale) {
                references.append(ref)
            }
        }
        guard !references.isEmpty else { return nil }
        return MeasureTarget(id: measureSession, revision: scene.sceneRevision,
            objectID: measureObjectID, instanceID: instance.id, name: "\(object.name) · Instance \(index + 1)",
            transform: instance.transform, size: SIMD3<Double>(object.mesh.bounds.size), references: references)
    }
}

@MainActor
struct MeasureScaleSheet: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let target: MeasureTarget
    @State private var choice = 0
    @State private var desired = ""
    @State private var inches: Bool

    init(target: MeasureTarget, inches: Bool) {
        self.target = target
        _inches = State(initialValue: inches)
    }

    private var reference: MeasureReference { target.references[choice] }
    private var unit: String { inches ? "in" : "mm" }
    private var result: SIMD3<Double>? {
        guard let input = TransformEntry.value(desired) else { return nil }
        return reference.target(input, inches: inches, scale: target.transform.scale)
    }

    private func dimensions(_ scale: SIMD3<Double>) -> String {
        let v = target.size * scale / (inches ? 25.4 : 1)
        return String(format: "%.3f × %.3f × %.3f", v.x, v.y, v.z) + " " + unit
    }

    var body: some View {
        let document = environment.document
        NavigationStack {
            Form {
                Section("Measured instance") {
                    Text(target.name)
                    Picker("Reference", selection: $choice) {
                        ForEach(target.references.indices, id: \.self) { i in
                            Text(target.references[i].title).tag(i)
                        }
                    }
                    .onChange(of: choice) { desired = "" }
                    Picker("Units", selection: $inches) {
                        Text("mm").tag(false)
                        Text("in").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: inches) { desired = "" }
                    LabeledContent("Current", value: String(format: "%.4f", reference.millimetres / (inches ? 25.4 : 1)) + " " + unit)
                    LabeledContent("Target (\(unit))") {
                        TextField("Length", text: $desired)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("measure.targetLength")
                    }
                }
                Section {
                    LabeledContent("Before", value: dimensions(target.transform.scale))
                    if let result {
                        LabeledContent("After", value: dimensions(result))
                        LabeledContent("Factor", value: String(format: "%.3f%%", 100 * result.x / target.transform.scaleX))
                    } else {
                        Text("Enter a different positive length. Each axis must remain within 1% to 10,000% of its original scale.")
                    }
                    if !target.matches(document) {
                        Text("The measured part changed or is busy. Close this sheet and measure again.")
                    }
                } header: {
                    Text("Local size before rotation")
                } footer: {
                    Text("Scales only the measured instance, keeping its proportions. Check placement on the plate after scaling.")
                }
            }
            .navigationTitle("Scale to measurement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        guard let result, target.matches(document) else { return }
                        dismiss()
                        Task { await document.scaleMeasurement(target, scale: result) }
                    }
                    .disabled(result == nil || !target.matches(document))
                    .accessibilityIdentifier("measure.applyScale")
                }
            }
        }
    }
}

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

    @State private var placement = RelativeTransform.Placement.axis
    @State private var direction = RelativeTransform.Snap.nearest
    @State private var pitches = ["", "", ""]
    @State private var anchors = ["", "", ""]
    @State private var fromPoint = ["", "", ""]
    @State private var toPoint = ["", "", ""]
    @State private var sizes = ["", "", ""]
    @State private var measured = ""
    @State private var desired = ""

    private func lengths(_ values: [String]) -> [Double?] {
        values.map { text in
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
            return (TransformEntry.value(text) ?? .nan) * mm
        }
    }

    private var correction: Double? {
        RelativeTransform.correction(measured: TransformEntry.value(measured),
                                     target: TransformEntry.value(desired))
    }

    private var gridPosition: SIMD3<Double>? {
        let base = lengths(anchors).map { $0 ?? 0 }
        guard base.allSatisfy({ $0.isFinite }) else { return nil }
        return RelativeTransform.snap(origin, pitch: lengths(pitches), anchor: SIMD3(base[0], base[1], base[2]),
                                      direction: direction, allowZ: allowZ)
    }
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
        if placement == .register {
            guard let translation = RelativeTransform.registration(from: lengths(fromPoint), to: lengths(toPoint),
                                                                   allowZ: allowZ) else { return nil }
            return reverse ? -translation : translation
        }
        if placement == .polar {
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
            if placement == .grid { return gridPosition }
            guard let offset else { return nil }
            return RelativeTransform.moved(origin, by: offset, allowZ: allowZ)
        case .scale:
            if factor == .exact {
                return RelativeTransform.resized(transform.scale, mesh: SIMD3<Double>(meshSize), targets: lengths(sizes))
            }
            if factor == .feature {
                guard let correction else { return nil }
                return RelativeTransform.scaled(transform.scale, by: correction)
            }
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
                        if kind == .move {
                            LabeledContent("Translation", value: summary(after - before))
                        } else if factor == .feature, let correction {
                            LabeledContent("Size change", value: String(format: "%.3f%% of current", correction * 100))
                        }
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
            pitches = ["", "", ""]
            anchors = ["", "", ""]
            fromPoint = ["", "", ""]
            toPoint = ["", "", ""]
            sizes = ["", "", ""]
            measured = ""
            desired = ""
        }
    }

    private func axes(_ prefix: String, _ values: Binding<[String]>, includeZ: Bool) -> some View {
        ForEach(0..<(includeZ ? 3 : 2), id: \.self) { axis in
            number("\(prefix) \(["X", "Y", "Z"][axis]) (\(unit))", text: values[axis])
        }
    }

    private var moveFields: some View {
        Section {
            Picker("Offset", selection: $placement) {
                ForEach(RelativeTransform.Placement.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            units
            switch placement {
            case .polar:
                number("Distance (\(unit))", text: $distance)
                number("Angle (°)", text: $bearing)
            case .axis:
                number("X (\(unit))", text: $x)
                number("Y (\(unit))", text: $y)
                if allowZ { number("Z (\(unit))", text: $z) }
            case .grid:
                Picker("Snap", selection: $direction) {
                    ForEach(RelativeTransform.Snap.allCases, id: \.self) { rule in
                        Text(rule.rawValue).tag(rule)
                    }
                }
                axes("Spacing", $pitches, includeZ: allowZ)
                axes("Grid origin", $anchors, includeZ: allowZ)
            case .register:
                axes("From", $fromPoint, includeZ: allowZ)
                axes("To", $toPoint, includeZ: allowZ)
            }
            if placement != .grid { Toggle("Reverse direction", isOn: $reverse) }
        } footer: {
            switch placement {
            case .grid:
                Text("Snap the instance position in Move coordinates. Use positive spacing for each active axis. Blank spacing skips an axis. The grid origin defaults to zero.")
            case .register:
                Text("Enter a known point on the model and its destination in the same coordinate system. Leave both fields blank for unchanged axes. This translates without rotating.")
            case .polar:
                Text("In the XY plane, 0° points along +X and 90° along +Y.")
            case .axis:
                Text(allowZ ? "Blank axes stay unchanged." :
                     "Blank axes stay unchanged. Choose Keep floating to move along Z.")
            }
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
            if factor == .exact {
                units
                axes("Target", $sizes, includeZ: true)
            }
            if factor == .feature {
                units
                number("Measured length (\(unit))", text: $measured)
                number("Target length (\(unit))", text: $desired)
            }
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
            switch factor {
            case .exact:
                Text("Set each local axis independently before rotation. Blank axes stay unchanged. This may change proportions.")
            case .feature:
                Text("Enter the current and desired length of the same feature. The whole instance scales uniformly. Printer and filament profiles stay unchanged.")
            case .longest, .box:
                Text("Uses local size before rotation. Blank limits are ignored. Check the rotated model on the plate.")
            default:
                Text("All three axes change by the same factor. Existing proportions are preserved.")
            }
        }
    }

    private func number(_ label: String, text: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField(kind == .move ? "—" : factor == .percent ? "100" : "—", text: text)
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
