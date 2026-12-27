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
