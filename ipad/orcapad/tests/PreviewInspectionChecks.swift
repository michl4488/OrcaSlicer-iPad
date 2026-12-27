// SPDX-License-Identifier: AGPL-3.0-only
let roles: [UInt8] = [1, 2, 4, 14, 15, 15]
precondition(PreviewPosition.hidingOthers(14, among: roles) == Set<UInt8>([1, 2, 4, 15]))
precondition(PreviewPosition.hidingOthers(2, among: [2]) == Set<UInt8>())
precondition(PreviewPosition.hidingOthers(3, among: roles) == nil)
precondition(PreviewPosition.hidingOthers(0, among: []) == nil)

func sample(plate: Range<Int>? = 5..<10, visible: ClosedRange<Int> = 6...8,
            single: Bool = false, previous: Int? = nil, move: Int = 7) -> PreviewPosition {
    PreviewPosition(identity: "slice:3", plate: plate, visible: visible, single: single,
                    previousLower: previous, move: move, scheme: "Speed", hidden: [2, 14],
                    travel: true, seams: false, retractions: false, wipes: true, toolChanges: true)
}

let saved = sample()
precondition(saved.summary == "Layers 7–9 · Move 7 · Speed")
precondition(saved.canRestore(identity: "slice:3", layers: 10, moves: 7))
precondition(!saved.canRestore(identity: "slice:4", layers: 10, moves: 7))
precondition(!saved.canRestore(identity: nil, layers: 10, moves: 7))
precondition(!saved.canRestore(identity: "slice:3", layers: 9, moves: 7))
precondition(!saved.canRestore(identity: "slice:3", layers: 10, moves: 6))
precondition(saved != sample(move: 0))
precondition(sample(plate: nil, move: 0).canRestore(identity: "slice:3", layers: 10, moves: 0))
let one = sample(visible: 7...7, single: true, previous: 5)
precondition(one.canRestore(identity: "slice:3", layers: 10, moves: 8))
precondition(one.summary == "Layer 8 · Move 7 · Speed")
for invalid in [sample(visible: 4...8), sample(visible: 6...10), sample(single: true),
                sample(move: -1), sample(visible: 7...7, single: true, previous: 4)] {
    precondition(!invalid.canRestore(identity: "slice:3", layers: 10, moves: 7))
}

var marks = [PreviewBookmark(name: "First", position: saved), PreviewBookmark(name: "Other", position: one)]
let target = marks[0].id
marks.swapAt(0, 1)
precondition(PreviewBookmark.edit(target, in: &marks, name: "  Seam  "))
precondition(marks[1].name == "Seam" && marks[1].position == saved)
precondition(!PreviewBookmark.edit(target, in: &marks, name: "Duplicate", replaceWith: one))
precondition(marks[1].name == "Seam")
let replacement = sample(move: 0)
precondition(PreviewBookmark.edit(target, in: &marks, name: "Start", replaceWith: replacement))
precondition(marks[1].id == target && marks[1].position == replacement && marks[0].position == one)
let foreign = PreviewPosition(identity: "slice:4", plate: nil, visible: 0...1, single: false, previousLower: nil,
                              move: 0, scheme: "Speed", hidden: [], travel: false, seams: false,
                              retractions: false, wipes: false, toolChanges: false)
precondition(!PreviewBookmark.edit(target, in: &marks, name: "", replaceWith: foreign))
marks.removeLast()
precondition(!PreviewBookmark.edit(target, in: &marks, name: "Deleted"))
