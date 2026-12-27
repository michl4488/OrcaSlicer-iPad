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
