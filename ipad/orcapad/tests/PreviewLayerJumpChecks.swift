// SPDX-License-Identifier: AGPL-3.0-only
let plate = 3..<8
for invalid in ["", "3", "9", "0", "3.5", "-1", String(Int.min), String(Int.max) + "0"] {
    precondition(PreviewLayerJump.index(number: invalid, in: plate) == nil)
}
precondition(PreviewLayerJump.index(number: " 4 ", in: plate) == 3)
precondition(PreviewLayerJump.index(number: "8", in: plate) == 7)
let heights: [Float] = [0.2, 0.35, 0.55, 0.2, 0.32, 0.58, 0.2, 0.4]
func findLayer(_ z: Double) -> Int? {
    PreviewLayerJump.nearest(z, in: plate) { heights[$0] }
}
precondition(findLayer(0.20) == 3)
precondition(findLayer(0.36) == 4) // Midpoint, earliest layer wins.
precondition(findLayer(0.39) == 7) // Z restarts on a later object.
precondition(findLayer(0.58) == 5)
for bad in [-0.1, 0.19, 0.60, .nan, .infinity, Double.greatestFiniteMagnitude] {
    precondition(findLayer(bad) == nil)
}
precondition(PreviewLayerJump.nearest(0.2, in: 0..<0) { _ in fatalError() } == nil)
precondition(PreviewLayerJump.nearest(0.2, in: 0..<1) { _ in .nan } == nil)
precondition(PreviewLayerJump.nearest(0.2, in: 0..<1) { _ in nil } == nil)

// Nonzero plate offset. Preserve the bottom anchor or move a cropped range.
precondition(PreviewLayerJump.interval(from: "4", through: "8", in: plate) == 3...7)
precondition(PreviewLayerJump.interval(from: "5", through: "5", in: plate) == 4...4)
for pair in [("3", "7"), ("4", "9"), ("7", "6"), ("", "7"), ("4", "8.0")] {
    precondition(PreviewLayerJump.interval(from: pair.0, through: pair.1, in: plate) == nil)
}
precondition(PreviewLayerJump.step(-1, lower: 3, upper: 7, in: plate) == 3...6)
precondition(PreviewLayerJump.step(1, lower: 4, upper: 6, in: plate) == 5...7)
precondition(PreviewLayerJump.step(-5, lower: 4, upper: 6, in: plate) == 3...3)
precondition(PreviewLayerJump.step(5, lower: 7, upper: 7, in: plate) == 7...7)
precondition(PreviewLayerJump.step(1, lower: 0, upper: 1, in: plate) == nil)
precondition(PreviewLayerJump.step(-1, lower: 0, upper: 0, in: 0..<0) == nil)
for lower in plate {
    for upper in lower..<plate.upperBound {
        for delta in [Int.min, -5, -1, 0, 1, 5, Int.max] {
            let result = PreviewLayerJump.step(delta, lower: lower, upper: upper, in: plate)!
            precondition(plate.contains(result.lowerBound) && plate.contains(result.upperBound))
            if lower == plate.lowerBound { precondition(result.lowerBound == lower) }
        }
    }
}
