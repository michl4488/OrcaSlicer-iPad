// SPDX-License-Identifier: AGPL-3.0-only
let pressures = [0.01, 0.25, 0.5, 0.75, 1.0, 1.5]
let sizes = pressures.map { PencilBrush.radius(8, force: $0, maximum: 1) }
precondition(sizes == sizes.sorted() && sizes[2] == 5 && sizes[4] == 8 && sizes[5] == 8)
precondition(PencilBrush.radius(0.5, force: 0.1, maximum: 2) == 0.5)
for value in [Double.nan, .infinity, -1, 0] {
    precondition(PencilBrush.radius(4, force: value, maximum: 1) == 4)
    precondition(PencilBrush.radius(4, force: 1, maximum: value) == 4)
}
for slot in 1...PencilBrush.maxSlots {
    let brush = Int32(slot)
    precondition(PencilBrush.toggleEraser(brush, previous: 1, limit: slot) == 0)
    precondition(PencilBrush.toggleEraser(0, previous: brush, limit: slot) == brush)
}
precondition(PencilBrush.toggleEraser(0, previous: 7, limit: 3) == 1)
precondition(PencilBrush.spacing(projectedRadius: 0) == 1)
precondition(PencilBrush.spacing(projectedRadius: 10) == 12)
precondition(PencilBrush.spacing(projectedRadius: .infinity) == 4)
precondition(PencilBrush.spacing(projectedRadius: 500) == 32)

let end = CGPoint(x: 30, y: 40)
let midpoint = PencilBrush.next(from: .zero, toward: end, spacing: 25)
precondition(midpoint == CGPoint(x: 15, y: 20))
precondition(PencilBrush.next(from: end, toward: .zero, spacing: 50) == .zero)
precondition(PencilBrush.next(from: end, toward: .zero, spacing: 51) == nil)
precondition(PencilBrush.next(from: end, toward: end, spacing: 0) == nil)
precondition(PencilBrush.maxDabs == 128)
