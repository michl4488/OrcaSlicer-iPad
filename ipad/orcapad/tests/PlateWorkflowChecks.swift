// SPDX-License-Identifier: AGPL-3.0-only
var inventory = PlateInventory(current: 1, plates: 2)
func blocked(_ data: PlateInventory, _ ready: Bool = true, _ busy: Bool = false, _ listed: Bool = true) -> Bool {
    data.sliceBlocker(ready: ready, busy: busy, machine: listed) != nil
}
precondition(blocked(inventory))
inventory.record(plate: -1, included: true)
inventory.record(plate: 2, included: true)
inventory.record(plate: 0, included: true)
inventory.record(plate: 1, included: false)
precondition(inventory.outside == 2 && inventory.elsewhere == 1 && inventory.excluded == 1 && blocked(inventory))
inventory.record(plate: 1, included: true)
precondition(inventory.printable == 1 && !blocked(inventory))
precondition(blocked(inventory, false) && blocked(inventory, true, true) && blocked(inventory, true, false, false))
precondition(blocked(PlateInventory(current: 2, plates: 2)))
let first = SlicePreviewKey(job: 1)
let restore = SlicePreviewKey(job: 1, explicitly: true)
let retry = SlicePreviewKey(job: 1, explicitly: true)
precondition(first.shouldLoad(after: nil) && !first.shouldLoad(after: first))
precondition(!SlicePreviewKey(job: nil).shouldLoad(after: first))
precondition(SlicePreviewKey(job: 1, restore: restore).shouldLoad(after: first))
precondition(!SlicePreviewKey(job: 1, restore: restore).shouldLoad(after: restore))
precondition(retry.shouldLoad(after: restore))
precondition(SlicePreviewKey(job: 2, restore: restore) == SlicePreviewKey(job: 2))
