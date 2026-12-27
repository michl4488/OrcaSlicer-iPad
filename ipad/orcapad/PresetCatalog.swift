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
