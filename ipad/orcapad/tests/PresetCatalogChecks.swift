// SPDX-License-Identifier: AGPL-3.0-only
let printer = "Bambu Lab A1 0.4 nozzle"
for query in ["", "  ", "a1 BBL", "BBL 0,4mm A1", "a1 0.4 mm", "0.4\tNozzle"] {
    precondition(PresetQuery(query).matches(name: printer, vendor: "BBL"))
}
for query in ["0,6mm", "A1 Prusa", "A1 0.4 0.8"] {
    precondition(!PresetQuery(query).matches(name: printer, vendor: "BBL"))
}
precondition(PresetQuery("standard 0,20 MK4").matches(name: "0.20mm Standard @MK4", vendor: "Prusa"))
precondition(PresetQuery("Prusa PLA").matches(name: "Generic PLA @MK4", vendor: "Prusa"))

// The old favorites payload must remain readable after sharing keys with history.
let old = Data(#"[{"kind":0,"origin":0,"name":"A1","vendor":"BBL"}]"#.utf8)
let favorites = try JSONDecoder().decode(Set<PresetKey>.self, from: old)
let a1 = PresetKey(kind: 0, origin: 0, vendor: "BBL", name: "A1")
precondition(favorites == [a1])
let user = PresetKey(kind: 0, origin: 1, vendor: "BBL", name: "A1")
let other = PresetKey(kind: 0, origin: 0, vendor: "Other", name: "A1")
let pla = PresetKey(kind: 1, origin: 0, vendor: "BBL", name: "PLA")
var history = Data("invalid".utf8)
precondition(PresetHistory.read(history).isEmpty)
for key in [a1, user, other, pla, a1] {
    history = PresetHistory.recording(key, in: history)
}
precondition(PresetHistory.read(history) == [a1, other, user, pla])
let available = [user, a1, pla]
let matches = PresetHistory.matching(history, kind: 0, in: available) { $0 }
precondition(matches == [a1, user])
for number in 0..<12 {
    history = PresetHistory.recording(PresetKey(kind: 0, origin: 0, vendor: "Test", name: String(number)), in: history)
}
let printers = PresetHistory.read(history).filter { $0.kind == 0 }
precondition(printers.count == 8 && printers.first?.name == "11" && printers.last?.name == "4")
precondition(PresetHistory.read(PresetHistory.clearing(0, in: history)) == [pla])
