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

precondition(PreviewLayerJump.nearest(0.2, in: plate, lastMatch: true) { heights[$0] } == 6)
precondition(PreviewLayerJump.nearest(0.36, in: plate, lastMatch: true) { heights[$0] } == 7)
precondition(PreviewLayerJump.relative(-2, from: 5, in: plate) == 3)
for offset in [-3, 3, Int.max, Int.min] {
    precondition(PreviewLayerJump.relative(offset, from: 5, in: plate) == nil)
}
for first in [Int.min, 3, 5, 6, Int.max] {
    for width in [1, 2, 4, 5, Int.max] {
        let span = PreviewLayerJump.window(start: first, count: width, in: plate)!
        precondition(span.count == min(width, plate.count))
        precondition(plate.contains(span.lowerBound) && plate.contains(span.upperBound))
    }
}
precondition(PreviewLayerJump.window(start: 6, count: 4, in: plate) == 4...7)
precondition(PreviewLayerJump.window(start: 0, count: 0, in: plate) == nil)
let seconds: [Float] = [0, 0, 0, 10, 20, 10, 15, 5]
func timed(_ amount: Double, percent: Bool) -> Int? {
    PreviewLayerJump.elapsed(amount, percent: percent, in: plate) { seconds[$0] }
}
precondition(timed(0, percent: true) == 3)
precondition(timed(50, percent: true) == 4)
precondition(timed(51, percent: true) == 5)
precondition(timed(100, percent: true) == 7)
precondition(timed(0.75, percent: false) == 6)
precondition(timed(1.1, percent: false) == nil)
for bad in [-1, 101, Double.nan, .infinity] { precondition(timed(bad, percent: true) == nil) }
precondition(PreviewLayerJump.elapsed(0, percent: true, in: plate) { _ in 0 } == nil)
precondition(PreviewLayerJump.elapsed(0, percent: true, in: plate) { _ in .nan } == nil)
let details = PreviewLayerJump.stats(in: 3...7) { (seconds[$0], $0) }!
precondition(details.seconds == 60 && details.moves == 25)
precondition(details.slowest == 4 && details.busiest == 7)
precondition(PreviewLayerJump.stats(in: 3...7) { _ in (.nan, 1) } == nil)
precondition(PreviewLayerJump.stats(in: 3...7) { _ in (1, Int.max) } == nil)

// Captured by PlatePackageChecks from the locally sliced, rotated second plate.
let csv = try String(contentsOfFile: "tests/CubeLayers.csv", encoding: .utf8)
let rows = csv.split(separator: "\n").dropFirst().map { $0.split(separator: ",") }
let offsets = rows.map { Int($0[1])! }
let counts = rows.map { Int($0[2])! }
let zs = rows.map { Float($0[0])! }
let total = counts.reduce(0, +)
precondition(rows.count == 100 && total == 44012)
for i in rows.indices {
    precondition(PreviewLayerJump.nearest(Double(zs[i]), in: rows.indices) { zs[$0] } == i)
    let only = PreviewLayerJump.segments(first: offsets, total: total, lower: i, upper: i, progress: Int.max)
    precondition(only == offsets[i]..<(offsets[i] + counts[i]))
    precondition(PreviewLayerJump.segments(first: offsets, total: total, lower: i, upper: i, progress: 0) == nil)
}
for layers in [rows.indices, 23..<77] {
    for reverse in [true, false] {
        for single in [true, false] {
            let order = reverse ? Array(layers.reversed()) : Array(layers)
            var cursor = order.last!
            var visited = 0
            for index in order {
                let frame = PreviewLayerJump.frame(at: cursor, in: layers, reverse: reverse,
                                                  single: single, starting: visited == 0)!
                let low = single ? index : layers.lowerBound
                precondition(frame == low...index)
                let visible = PreviewLayerJump.segments(first: offsets, total: total, lower: frame.lowerBound,
                                                        upper: frame.upperBound, progress: counts[index])
                precondition(visible == offsets[low]..<(offsets[index] + counts[index]))
                visited += counts[index]
                cursor = frame.upperBound
            }
            precondition(visited == counts[layers].reduce(0, +))
            precondition(PreviewLayerJump.frame(at: cursor, in: layers, reverse: reverse,
                                               single: single, starting: false) == nil)
        }
    }
}
precondition(PreviewLayerJump.frame(at: 43, in: rows.indices, reverse: false, single: true, starting: true) == 43...43)
precondition(PreviewLayerJump.frame(at: 0, in: 1..<4, reverse: false, single: false, starting: true) == nil)
precondition(PreviewLayerJump.segments(first: offsets, total: total, lower: -1, upper: 0, progress: 1) == nil)
precondition(PreviewLayerJump.segments(first: offsets, total: total, lower: 0, upper: 100, progress: 1) == nil)
precondition(PreviewLayerJump.segments(first: [0, 3], total: 2, lower: 0, upper: 0, progress: 1) == nil)
