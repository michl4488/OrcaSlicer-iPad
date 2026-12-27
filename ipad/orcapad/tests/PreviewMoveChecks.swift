// SPDX-License-Identifier: AGPL-3.0-only
// The adjacent layers both contain tempting matches.
let events = ["seam", "travel", "seam", "outer wall", "tool change", "seam", "wipe", "seam"]
let moves = PreviewMoves(first: 1, count: 6, total: events.count)!
precondition(moves.position(" 0 ") == 0 && moves.position("6") == 6)
precondition(moves.segment(at: 0) == nil && moves.segment(at: 1) == 1)
precondition(moves.segment(at: 6) == 6 && moves.segment(at: 7) == nil)
for bad in ["", "-1", "7", "2.5", "1e2", String(Int.max) + "0"] {
    precondition(moves.position(bad) == nil)
}
for position in -1...7 {
    for forward in [true, false] {
        for event in Set(events + ["pause"]) {
            let valid = (0...6).contains(position)
            let matches = (1...6).filter { cursor in
                valid && (forward ? cursor > position : cursor < position) && events[cursor] == event
            }
            let actual = moves.seek(from: position, forward: forward) { index in
                precondition((1...6).contains(index))
                return events[index] == event
            }
            precondition(actual == (forward ? matches.first : matches.last))
        }
    }
}
let late = PreviewMoves(first: 100, count: 3, total: 103)!
precondition(late.seek(from: 0, forward: true) { $0 == 102 } == 3)
precondition(late.seek(from: 3, forward: false) { $0 == 100 } == 1)
precondition(PreviewMoves(first: -1, count: 1, total: 8) == nil)
precondition(PreviewMoves(first: 0, count: 0, total: 8) == nil)
precondition(PreviewMoves(first: Int.max, count: 1, total: Int.max) == nil)
let last = PreviewMoves(first: Int.max - 1, count: 1, total: Int.max)!
precondition(last.segment(at: 1) == Int.max - 1)
precondition(last.seek(from: 1, forward: true) { _ in fatalError() } == nil)

precondition(moves.percentage(-1) == nil && moves.percentage(101) == nil)
precondition(moves.percentage(25) == 2 && moves.percentage(50) == 3 && moves.percentage(75) == 5)
let huge = PreviewMoves(first: 0, count: Int.max, total: Int.max)!
precondition(huge.percentage(100) == Int.max)
precondition(PreviewPlayback(count: 0, range: nil, reverse: false, precise: false) == nil)
for invalid in [-1...2, 1...1, 1...7] {
    precondition(PreviewPlayback(count: 6, range: invalid, reverse: false, precise: false) == nil)
}
for backwards in [false, true] {
    let plan = PreviewPlayback(count: 15, range: 3...10, reverse: backwards, precise: true)!
    let start = backwards ? 10 : 3
    let end = backwards ? 3 : 10
    precondition(plan.start(at: 5) == 5 && plan.start(at: end) == start)
    precondition(plan.start(at: 14) == start && plan.next(after: 2) == nil)
    var cursor = start
    for _ in 0..<7 {
        let next = plan.next(after: cursor)!
        precondition(next - cursor == (backwards ? -1 : 1))
        cursor = next
    }
    precondition(cursor == end && plan.next(after: end) == nil)
    for count in [1, 240, 241, 2399, Int.max] {
        let fast = PreviewPlayback(count: count, range: nil, reverse: backwards, precise: false)!
        var current = backwards ? count : 0
        for _ in 0..<240 {
            guard let next = fast.next(after: current) else { break }
            precondition(backwards ? next < current : next > current)
            current = next
        }
        precondition(current == (backwards ? 0 : count) && fast.next(after: current) == nil)
    }
}

// Engine coordinates are in millimetres. Use Double for the subtraction.
precondition(PreviewMoves.length(from: .zero, to: SIMD3(3, 4, 12)) == 13)
precondition(PreviewMoves.length(from: SIMD3(2, 3, 4), to: SIMD3(2, 3, 4)) == 0)
precondition(PreviewMoves.length(from: .zero, to: SIMD3(.infinity, 0, 0)) == nil)
let threshold = PreviewMoves.Limits(0.2, 0.4)!
precondition(threshold.includes(0.2) && threshold.includes(0.4))
precondition(!threshold.includes(0.41) && !threshold.includes(.nan))
precondition(PreviewMoves.Limits(1.1, 1) == nil)
precondition(PreviewMoves.Limits(.greatestFiniteMagnitude, nil) == nil)
precondition(PreviewMoves.Limits(nil, .nan) == nil)
precondition(PreviewMoves.Limits(nil, 0)!.includes(0))
precondition(PreviewMoves.Limits(0, nil)!.includes(100))
let flow: [Float] = [900, 0.1, 0.3, .nan, 0.4, 0.4, 0.2, -900]
for highest in [false, true] {
    let result = moves.extreme(highest: highest) { index in
        precondition((1...6).contains(index))
        return threshold.includes(flow[index]) ? flow[index] : nil
    }
    precondition(result == (highest ? 4 : 6))
    precondition(moves.extreme(highest: highest) { _ in nil } == nil)
    precondition(moves.extreme(highest: highest) { _ in .infinity } == nil)
}
precondition(late.extreme(highest: true) { index in Float(index) } == 3)

func pathSample(_ kind: MoveInterval.Kind, _ tool: UInt8, _ role: UInt8,
                _ x: Float, _ y: Float, _ seconds: Float, _ rate: Float = 0) -> MoveInterval.Sample {
    .init(kind: kind, tool: tool, role: role, start: .zero, end: SIMD3(x, y, 0),
          point: kind == .retract || kind == .toolChange, seconds: seconds, flow: rate)
}
precondition(MoveInterval(0, 4, in: moves) == nil)
precondition(MoveInterval(3, 2, in: moves) == nil)
precondition(MoveInterval(1, 7, in: moves) == nil)
var interval = MoveInterval(2, 6, in: moves)!
for sample in [pathSample(.travel, 0, 0, 6, 8, 2),
               pathSample(.extrusion, 1, 2, -3, 4, 3, 12),
               pathSample(.retract, 1, 2, 0, 0, .nan),
               pathSample(.toolChange, 0, 0, 0, 0, 0),
               pathSample(.extrusion, 0, 2, 1, 0, 3, 13)] {
    precondition(interval.append(sample))
}
precondition(interval.processed == 5 && interval.retractions == 1 && interval.changes == 1)
precondition(interval.travel.distance == 10 && interval.extrusions.distance == 6)
precondition(interval.longestTravel?.position == 2 && interval.longestTime?.position == 3)
precondition(interval.peakFlow?.position == 6 && interval.peakFlow?.value == 13)
precondition(interval.tools[1]?.first == 3 && interval.tools[0]?.last == 6)
precondition(interval.roles[2]?.count == 2 && interval.roles[2]?.distance == 6)
precondition(interval.low == SIMD3(-3, 0, 0) && interval.high == SIMD3(1, 4, 0))
precondition(interval.seconds == 8 && interval.unknownTime == 1)
precondition(!interval.append(pathSample(.travel, 0, 0, 9, 0, 0)))
var invalidPath = MoveInterval(1, 1, in: moves)!
precondition(!invalidPath.append(pathSample(.extrusion, 0, 0, .nan, 1, 5)))
precondition(invalidPath.processed == 0 && invalidPath.tools.isEmpty)
