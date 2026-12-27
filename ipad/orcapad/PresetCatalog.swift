// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-27. See ../AUTHORS.md.
import Foundation

/// Search labels only. Nozzle capabilities and compatibility come from the engine.
struct PresetQuery {
    private struct Term {
        let text: String
        let excluded: Bool
        var millimetres: Double?
    }

    private let terms: [Term]

    init(_ input: String) {
        // iPadOS may substitute smart quotes while the user is typing.
        var quoted = false
        var token = ""
        var words = [String]()
        for c in input.lowercased() {
            if c == "\"" || c == "“" || c == "”" || c == "„" {
                quoted.toggle()
            } else if c.isWhitespace && !quoted {
                if !token.isEmpty {
                    words.append(token)
                    token = ""
                }
            } else {
                token.append(c)
            }
        }
        if !token.isEmpty { words.append(token) }

        var parsed = [Term]()
        for word in words {
            let excluded = word.hasPrefix("-") && word.count > 1
            var text = excluded ? String(word.dropFirst()) : word
            if text == "mm", !excluded, let previous = parsed.last, previous.millimetres == nil,
               let value = Self.number(previous.text) {
                parsed[parsed.count - 1].millimetres = value
                continue
            }
            if text.contains(","), Self.number(text.replacingOccurrences(of: "mm", with: "")) != nil {
                text = text.replacingOccurrences(of: ",", with: ".")
            }
            let value = text.hasSuffix("mm") ? Self.number(String(text.dropLast(2))) : nil
            parsed.append(Term(text: text, excluded: excluded, millimetres: value))
        }
        terms = parsed
    }

    private static func number(_ text: String) -> Double? {
        guard !text.isEmpty, text.allSatisfy({ $0.isNumber || $0 == "." || $0 == "," }),
              let value = Double(text.replacingOccurrences(of: ",", with: ".")), value.isFinite else { return nil }
        return value
    }

    /// Match a complete numeric label, including forms such as 0.40mm or 0.4 nozzle.
    private static func contains(_ mm: Double, in name: String) -> Bool {
        name.split(whereSeparator: { $0.isWhitespace || "()[]/@+".contains($0) }).contains { word in
            var raw = word.lowercased()
            // Prusa high-flow printer labels include HF0.4 and HF0.6.
            if raw.hasPrefix("hf") { raw.removeFirst(2) }
            if raw.hasSuffix("mm") { raw.removeLast(2) }
            return number(raw) == mm
        }
    }

    func matches(name: String, vendor: String) -> Bool {
        terms.allSatisfy { term in
            let found: Bool
            if let mm = term.millimetres {
                found = Self.contains(mm, in: name)
            } else {
                found = name.localizedCaseInsensitiveContains(term.text)
                    || vendor.localizedCaseInsensitiveContains(term.text)
            }
            return found != term.excluded
        }
    }
}

/// Preserve the existing favorites JSON layout. A label alone is not an identity.
struct PresetKey: Codable, Hashable {
    let kind: Int32
    let origin: UInt8
    let vendor: String
    let name: String
}

enum PresetHistory {
    static let defaultsKey = "ipadOrca.recentPresets.v1"
    static let limit = 8

    static func read(_ data: Data) -> [PresetKey] {
        (try? JSONDecoder().decode([PresetKey].self, from: data)) ?? []
    }

    static func recording(_ key: PresetKey, in data: Data) -> Data {
        let old = read(data)
        let same = old.filter { $0.kind == key.kind && $0 != key }.prefix(limit - 1)
        let updated = [key] + Array(same) + old.filter { $0.kind != key.kind }
        return (try? JSONEncoder().encode(updated)) ?? data
    }

    static func matching<Entry>(_ data: Data, kind: Int32, in entries: [Entry],
                                key: (Entry) -> PresetKey) -> [Entry] {
        read(data).filter { $0.kind == kind }.compactMap { recent in
            entries.first { key($0) == recent }
        }
    }

    static func removing(_ key: PresetKey, in data: Data) -> Data {
        let existing = read(data)
        guard existing.contains(key) else { return data }
        return (try? JSONEncoder().encode(existing.filter { $0 != key })) ?? data
    }

    static func clearing(_ kind: Int32, in data: Data) -> Data {
        (try? JSONEncoder().encode(read(data).filter { $0.kind != kind })) ?? data
    }
}

#if os(iOS)
import OrcaBridge

extension PresetKey {
    init(_ kind: PresetKind, _ entry: PresetEntry) {
        self.init(kind: kind.rawValue, origin: entry.origin.rawValue, vendor: entry.vendor, name: entry.name)
    }
}

extension PresetStore {
    /// Called only after an explicit selection and a successful engine readback.
    func rememberProfile(_ kind: PresetKind, name: String) {
        guard let entry = names(for: kind).first(where: { $0.name == name }),
              entry.origin == .system || entry.origin == .user else { return }
        let defaults = UserDefaults.standard
        let data = defaults.data(forKey: PresetHistory.defaultsKey) ?? Data()
        defaults.set(PresetHistory.recording(PresetKey(kind, entry), in: data),
                     forKey: PresetHistory.defaultsKey)
    }
}
#endif
