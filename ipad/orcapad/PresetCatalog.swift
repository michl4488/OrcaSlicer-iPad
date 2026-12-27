// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import Foundation

/// Search labels only. Nozzle capabilities and compatibility come from the engine.
struct PresetQuery {
    private let terms: [String]

    init(_ input: String) {
        var words = [String]()
        for part in input.split(whereSeparator: { $0.isWhitespace }) {
            var token = part.lowercased().replacingOccurrences(of: ",", with: ".")
            if token == "mm", let previous = words.last, Double(previous) != nil { continue }
            if token.hasSuffix("mm"), Double(token.dropLast(2)) != nil { token.removeLast(2) }
            words.append(token)
        }
        terms = words
    }

    func matches(name: String, vendor: String) -> Bool {
        terms.allSatisfy { term in
            name.localizedCaseInsensitiveContains(term) || vendor.localizedCaseInsensitiveContains(term)
        }
    }
}
