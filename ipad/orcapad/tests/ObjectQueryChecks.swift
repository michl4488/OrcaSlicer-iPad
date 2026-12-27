// SPDX-License-Identifier: AGPL-3.0-only
var query = ObjectQuery()
precondition(!query.filtering)
query.order = .triangles
precondition(!query.filtering)
query.text = "  CASE   left blocker "
precondition(query.accepts(name: "Case", parts: ["Left ear", "Support blocker"], hidden: false))
precondition(!query.accepts(name: "Case", parts: ["Left ear"], hidden: true))
query.text = ""
query.visibility = .hidden
precondition(query.accepts(name: "Case", parts: [], hidden: true))
precondition(!query.accepts(name: "Case", parts: [], hidden: false))
query.visibility = .visible
precondition(!query.accepts(name: "Case", parts: [], hidden: true))
query = ObjectQuery()
query.location = .current
query.status = .printable
// A printable instance on a different plate must not satisfy this query.
let copies = [(0, false), (1, true), (-1, false), (0, true)]
func results(_ filter: ObjectQuery) -> [Int] {
    copies.indices.filter { i in
        filter.accepts(plate: copies[i].0, current: 0, printable: copies[i].1, selected: i == 1)
    }
}
precondition(results(query) == [3])
query.status = .excluded
precondition(results(query) == [0])
query.location = .unassigned
precondition(results(query) == [2])
query.status = .selected
precondition(results(query).isEmpty)
query.location = .all
precondition(results(query) == [1])
query.status = .all
precondition(results(query) == [0, 1, 2, 3])
