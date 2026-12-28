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

// Quotes, vendor exclusions and full-size tokens share one query with Setup.
for phrase in ["\"Bambu Lab A1\" -mini 0,40mm", "“bambu lab” -Prusa", "„Lab A1“ 0.40 mm"] {
    precondition(PresetQuery(phrase).matches(name: printer, vendor: "BBL"))
}
for phrase in ["\"Bambu A1\"", "-\"Lab A1\"", "-BBL", "-0,4 mm", "0.04mm"] {
    precondition(!PresetQuery(phrase).matches(name: printer, vendor: "BBL"))
}
let nozzle = PresetQuery("0,40 mm")
for label in ["Prusa MK4 MMU3 HF0.4 nozzle", "0.4+0.6", "0.6+0.4", "0.400mm Standard"] {
    precondition(nozzle.matches(name: label, vendor: ""))
}
for label in ["0.45mm", "10.4 nozzle", "HF0.42", "0.04mm", "A1 0.6 nozzle"] {
    precondition(!nozzle.matches(name: label, vendor: ""))
}
precondition(!PresetQuery("\"Lab A1\" -mini").matches(name: "Bambu Lab A1 mini", vendor: "BBL"))
precondition(PresetQuery("PLA-CF -silk").matches(name: "Generic PLA-CF", vendor: "Generic"))
var recent = Data()
for key in [user, other, a1, pla] { recent = PresetHistory.recording(key, in: recent) }
let removed = PresetHistory.removing(a1, in: recent)
precondition(PresetHistory.read(removed) == [pla, other, user])
precondition(PresetHistory.removing(a1, in: removed) == removed)
precondition(PresetHistory.removing(a1, in: old) != old)
precondition(favorites == [a1])

func testPresetSets() {
    let process = PresetKey(kind: 2, origin: 0, vendor: "BBL", name: "0.20mm Standard")
    let set = SavedPresetSet(title: "Daily print", printer: a1, filament: pla, process: process)
    let empty = Data()
    let data = SavedPresetSet.inserting(set, in: empty)!
    precondition(SavedPresetSet.decode(data) == [set])
    precondition(set.includes(PresetQuery("daily PLA Standard")))
    precondition(!set.includes(PresetQuery("Prusa")))
    precondition(SavedPresetSet.label("  Home  ") == "Home")
    precondition(SavedPresetSet.label("  ") == nil && SavedPresetSet.label("One\nTwo") == nil)
    precondition(SavedPresetSet.label(String(repeating: "b", count: 65)) == nil)
    let duplicate = SavedPresetSet(title: "DAILY PRINT", printer: user, filament: pla, process: process)
    precondition(SavedPresetSet.inserting(duplicate, in: data) == nil)
    precondition(duplicate.removing(from: data) == nil)
    precondition(SavedPresetSet.unique("A1", among: [a1, other]) == nil)
    precondition(SavedPresetSet.unique("A1", among: [a1, user]) == nil)
    precondition(SavedPresetSet.unique("A1", among: [a1]) == a1)
    precondition(SavedPresetSet.unique("Missing", among: [a1]) == nil)
    let corrupt = Data("invalid".utf8)
    precondition(SavedPresetSet.inserting(set, in: corrupt) == nil)
    precondition(set.removing(from: corrupt) == nil)
    let removed = set.removing(from: data)!
    precondition(SavedPresetSet.decode(removed) == [])
}
testPresetSets()

// Existing v1 sets have no settings field. Save a recipe alongside one and
// ensure that unrelated options (especially machine G-code) cannot leak in.
do {
    let process = PresetKey(kind: 2, origin: 0, vendor: "BBL", name: "0.20mm Standard")
    let old = SavedPresetSet(title: "Original", printer: a1, filament: pla, process: process)
    let before = SavedPresetSet.inserting(old, in: Data())!
    precondition(!String(decoding: before, as: UTF8.self).contains("settings"))
    let fields = ["sparse_infill_pattern": "gyroid", "sparse_infill_density": "15%",
                  "enable_support": "0", "enable_prime_tower": "0", "machine_start_gcode": "private"]
    let plate = "Textured PEI Plate"
    let settings = SavedProcessSettings(plate: plate, config: fields)!
    precondition(settings.ordinal(in: ["Cool Plate", plate]) == 2)
    precondition(settings.ordinal(in: [plate, plate]) == nil && settings.ordinal(in: ["Other"]) == nil)
    let set = SavedPresetSet(title: "Reference", printer: a1, filament: pla, process: process, settings: settings)
    let data = SavedPresetSet.inserting(set, in: before)!
    precondition(SavedPresetSet.decode(data) == [set, old])
    precondition(set.includes(PresetQuery("Textured gyroid 15%")))
    let saved = String(decoding: data, as: UTF8.self)
    precondition(!saved.contains("private") && !saved.contains("machine_start_gcode"))
    precondition(SavedPresetSet.decode(Data(saved.replacingOccurrences(of: "15%", with: "101%").utf8)) == nil)
    for (key, value) in [("sparse_infill_density", "nan%"), ("sparse_infill_density", "-1%"),
                         ("sparse_infill_density", "15"), ("sparse_infill_density", "1.5.0%"),
                         ("enable_support", "yes"), ("enable_prime_tower", "2"),
                         ("sparse_infill_pattern", "gyroid\0grid")] {
        var changed = fields
        changed[key] = value
        precondition(SavedProcessSettings(plate: plate, config: changed) == nil)
    }
    precondition(SavedProcessSettings(plate: plate, config: [:]) == nil)
}

// Captured values from the resolved A1/MK4 host checks. Only the reviewed
// options may survive a change of printer within this session.
do {
    let a1 = ProfileReference(printer: printer, filament: "Bambu PLA Basic @BBL A1",
                              process: "0.20mm Standard @BBL A1", resolved: [
        "nozzle_diameter": "0.4", "printable_height": "256", "layer_height": "0.2",
        "textured_plate_temp": "65", "sparse_infill_pattern": "gyroid",
        "machine_start_gcode": "private", "print_host": "private"
    ])
    let mk4 = ProfileReference(printer: "Prusa MK4 0.4 nozzle", filament: "Generic PLA @Prusa MK4",
                               process: "0.20mm Standard @MK4", resolved: [
        "nozzle_diameter": "0.4", "printable_height": "220", "layer_height": "0.2",
        "textured_plate_temp": "60", "sparse_infill_pattern": "crosshatch"
    ])
    precondition(a1.values.count == 5 && !a1.values.values.contains("private"))
    precondition(mk4.rows(comparedTo: a1, changesOnly: true, search: "") ==
                 ["printable_height", "textured_plate_temp", "sparse_infill_pattern"])
    precondition(mk4.rows(comparedTo: a1, changesOnly: true, search: " GYROID ") == ["sparse_infill_pattern"])
    precondition(mk4.rows(comparedTo: a1, changesOnly: false, search: "layer height") == ["layer_height"])
    precondition(mk4.rows(comparedTo: a1, changesOnly: true, search: "60") == ["textured_plate_temp"])
    precondition(mk4.rows(comparedTo: mk4, changesOnly: true, search: "").isEmpty)
    let empty = ProfileReference(printer: "", filament: "", process: "", resolved: [:])
    precondition(a1.rows(comparedTo: empty, changesOnly: true, search: "").count == 5)
    precondition(empty.rows(comparedTo: mk4, changesOnly: true, search: "").count == 5)
    precondition(Set(ProfileReference.keys).count == ProfileReference.keys.count)
}
