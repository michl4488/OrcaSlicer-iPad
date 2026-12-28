// SPDX-License-Identifier: AGPL-3.0-only
// Swift interpreter checks for single-instance moves and proportional resizing.
let origin = SIMD3<Double>(100, 100, 10)
precondition(RelativeTransform.moved(origin, by: SIMD3(12.5, -2.25, 0), allowZ: false) == SIMD3(112.5, 97.75, 10))
precondition(RelativeTransform.moved(origin, by: .zero, allowZ: true) == nil)
let down = SIMD3<Double>(0, 0, -2)
precondition(RelativeTransform.moved(origin, by: down, allowZ: false) == nil)
precondition(RelativeTransform.moved(origin, by: down, allowZ: true) == SIMD3(100, 100, 8))
for invalid in [Double.nan, .infinity, .greatestFiniteMagnitude] {
    precondition(RelativeTransform.moved(origin, by: SIMD3(invalid, 0, 0), allowZ: true) == nil)
}

let ratio = RelativeTransform.Factor.percent.multiplier(125)!
let axes = SIMD3<Double>(1, 2, 0.5)
precondition(RelativeTransform.scaled(axes, by: ratio) == SIMD3(1.25, 2.5, 0.625))
precondition(RelativeTransform.Factor.percent.multiplier(nil) == nil)
for invalid in [Double.nan, .infinity, 0, -10] {
    precondition(RelativeTransform.Factor.percent.multiplier(invalid) == nil)
}
for invalid in [Double.nan, .infinity, 0, -1, 1, 0.019, 50.1] {
    precondition(RelativeTransform.scaled(axes, by: invalid) == nil)
}
precondition(RelativeTransform.scaled(axes, by: 0.02)?.z == 0.01)
precondition(RelativeTransform.scaled(axes, by: 50)?.y == 100)
let toMM = RelativeTransform.Factor.inches.multiplier(nil)!
let toInches = RelativeTransform.Factor.millimetres.multiplier(nil)!
let converted = RelativeTransform.scaled(axes, by: toMM)!
precondition(converted.x == 25.4)
let restored = RelativeTransform.scaled(converted, by: toInches)!
for axis in 0..<3 {
    precondition(abs(restored[axis] - axes[axis]) < 1e-12)
}

let north = RelativeTransform.polar(distance: 1, degrees: 450)!
precondition(north == SIMD3(0, 1, 0))
precondition(RelativeTransform.offsetMM(north, inches: true, reverse: true) == SIMD3(0, -25.4, 0))
precondition(RelativeTransform.offsetMM(down, inches: false, reverse: true) == SIMD3(0, 0, 2))
precondition(RelativeTransform.polar(distance: -1, degrees: 0) == nil)
precondition(RelativeTransform.polar(distance: 1, degrees: .nan) == nil)
let diagonal = RelativeTransform.polar(distance: 10, degrees: -45)!
precondition(abs(diagonal.x + diagonal.y) < 1e-12 && diagonal.x > 0)

let local = SIMD3<Double>(40, 20, 10)
let fit = RelativeTransform.fit(local, limits: [32, 15, nil], shrinkOnly: false)!
precondition(fit.axis == 1 && fit.ratio == 0.75)
precondition(local * fit.ratio == SIMD3(30, 15, 7.5))
precondition(RelativeTransform.fit(local, limits: [80, 80, 80], shrinkOnly: false)?.ratio == 2)
precondition(RelativeTransform.fit(local, limits: [80, 80, 80], shrinkOnly: true) == nil)
precondition(RelativeTransform.fit(local, limits: [nil, nil, nil], shrinkOnly: false) == nil)
precondition(RelativeTransform.fit(.zero, limits: [1, 1, 1], shrinkOnly: false) == nil)
for bad in [Double.nan, .infinity, -1, 0] {
    precondition(RelativeTransform.fit(local, limits: [30, bad, nil], shrinkOnly: false) == nil)
}
precondition(RelativeTransform.scaled(SIMD3(1, 99, 1), by: 1.1) == nil)

// Snap the displayed origin, including negative positions, phase and locked Z.
let gridStart = SIMD3<Double>(-3, 5, 11)
let anchor = SIMD3<Double>(0, 1, 0)
func snapped(_ rule: RelativeTransform.Snap, _ spacing: [Double?]) -> SIMD3<Double>? {
    RelativeTransform.snap(gridStart, pitch: spacing, anchor: anchor, direction: rule, allowZ: false)
}
precondition(snapped(.nearest, [2, 3, nil]) == SIMD3(-4, 4, 11))
precondition(snapped(.upper, [2, 3, nil]) == SIMD3(-2, 7, 11))
precondition(snapped(.lower, [nil, 3, nil]) == SIMD3(-3, 4, 11))
precondition(snapped(.upper, [3, 4, nil]) == nil)
precondition(snapped(.nearest, [2, 3, 1]) == nil)
precondition(snapped(.lower, [2, .nan, nil]) == nil)
precondition(RelativeTransform.snap(SIMD3(0.3, 0, 0), pitch: [0.1, nil, nil],
                                    anchor: .zero, direction: .lower, allowZ: false) == nil)
let translation = RelativeTransform.registration(from: [0, nil, 12], to: [-2, nil, 14], allowZ: true)
precondition(translation == SIMD3(-2, 0, 2))
precondition(RelativeTransform.registration(from: [0, nil, 12], to: [-2, nil, 14], allowZ: false) == nil)
precondition(RelativeTransform.registration(from: [0, nil, nil], to: [2, 1, nil], allowZ: true) == nil)
let rawSize = SIMD3<Double>(20, 10, 0)
precondition(RelativeTransform.resized(axes, mesh: rawSize, targets: [40, 5, nil]) == SIMD3(2, 0.5, 0.5))
precondition(RelativeTransform.resized(axes, mesh: rawSize, targets: [40, nil, 5]) == nil)
precondition(RelativeTransform.resized(axes, mesh: rawSize, targets: [40, 1100, nil]) == nil)
precondition(RelativeTransform.correction(measured: 20, target: 25) == 1.25)
for bad in [Double.nan, .infinity, -2, 0] {
    precondition(RelativeTransform.correction(measured: bad, target: 25) == nil)
    precondition(RelativeTransform.correction(measured: 25, target: bad) == nil)
    precondition(RelativeTransform.resized(axes, mesh: rawSize, targets: [40, bad, nil]) == nil)
}

// Distances come from the engine in mm. Edges use the instance's transformed vector.
func checkMeasurementScale() {
    let edge = MeasureReference.edge("A", vector: SIMD3(-3, 0, 4))!
    precondition(edge.millimetres == 5)
    let scale = SIMD3<Double>(0.5, 2, 1)
    let resized = edge.target(10, inches: false, scale: scale)
    precondition(resized == SIMD3(1, 4, 2))
    let circle = MeasureReference("Diameter", length: 12.7)!
    precondition(circle.target(1, inches: true, scale: scale) == resized)
    precondition(circle.target(0.5, inches: true, scale: scale) == nil)
    precondition(edge.target(251, inches: false, scale: scale) == nil)
    precondition(edge.target(0.09, inches: false, scale: scale) == nil)
    precondition(MeasureReference.edge("A", vector: .zero) == nil)
    precondition(MeasureReference.edge("B", vector: SIMD3(.nan, 2, 3)) == nil)
    for bad in [Double.nan, .infinity, -1, 0] {
        precondition(MeasureReference("Invalid", length: bad) == nil)
        precondition(edge.target(bad, inches: false, scale: scale) == nil)
    }
}
checkMeasurementScale()
