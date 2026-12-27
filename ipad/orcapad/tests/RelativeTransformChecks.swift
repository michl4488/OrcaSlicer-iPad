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
