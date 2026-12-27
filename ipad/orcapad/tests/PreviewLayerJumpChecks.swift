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
