// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca integration, 2026-12-27. See ../AUTHORS.md.
import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Revisions are scoped to one engine document. New projects can repeat them.
struct SceneRevision: Hashable, Sendable {
    let document: UInt64
    let revision: UInt64
}

struct SessionRevision: Equatable, Sendable {
    let scene: SceneRevision
    let config: Int
}

/// Explicit replacement applies only to the project shown in the confirmation.
struct ProjectFile: Sendable, Equatable {
    let url: URL

    static func baseName(_ input: String) -> String? {
        var name = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.lowercased().hasSuffix(".3mf") {
            name.removeLast(4)
            name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !name.isEmpty, !name.hasPrefix("."), !name.hasSuffix("."),
              !name.lowercased().hasSuffix(".gcode"), !name.lowercased().hasSuffix(".3mf"),
              name.rangeOfCharacter(from: .controlCharacters) == nil,
              !name.contains("/"), !name.contains(":"), !name.contains("\\"),
              name.utf8.count <= 251 else { return nil }
        return name
    }

    struct Existing: Sendable, Equatable {
        let url: URL
        let inode: UInt64
        let modified: Date
        let size: UInt64
    }

    var existing: Existing? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              attrs[.type] as? FileAttributeType == .typeRegular,
              let inode = attrs[.systemFileNumber] as? NSNumber,
              let modified = attrs[.modificationDate] as? Date,
              let size = attrs[.size] as? NSNumber else { return nil }
        return Existing(url: url, inode: inode.uint64Value, modified: modified, size: size.uint64Value)
    }

    /// Publish a complete file without replacing a name taken since the dialog opened.
    func save(replacing approved: Existing? = nil, write: (URL) throws -> Void) throws -> URL {
        try SessionArchive.stage(beside: url, save: write) { staged in
            if let approved {
                guard existing == approved else { throw CocoaError(.fileWriteFileExists) }
                try SessionArchive.replace(staged, destination: url)
                return url
            }
            // Hard links publish the staged file on the same local volume.
            // Unlike a fileExists check followed by rename, link cannot overwrite.
            let stem = url.deletingPathExtension().lastPathComponent
            for number in 1...999 {
                let target = number == 1 ? url : url.deletingLastPathComponent()
                    .appendingPathComponent("\(stem) (\(number)).3mf")
                if link(staged.path, target.path) == 0 { return target }
                let code = errno
                if code != EEXIST { throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO) }
            }
            throw CocoaError(.fileWriteFileExists)
        }
    }
}

enum SessionArchive {
    /// Keep a failed or interrupted write away from the last restorable session.
    /// The original engine still owns 3MF serialization.
    static func write(to destination: URL, save: (URL) throws -> Void) throws {
        try stage(beside: destination, save: save) { temporary in
            try replace(temporary, destination: destination)
        }
    }

    fileprivate static func stage<T>(
        beside destination: URL, save: (URL) throws -> Void, publish: (URL) throws -> T
    ) throws -> T {
        let files = FileManager.default
        let folder = destination.deletingLastPathComponent()
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let temporary = folder.appendingPathComponent(".pending-\(UUID().uuidString).3mf")
        defer { try? files.removeItem(at: temporary) }
        try save(temporary)
        let attributes = try files.attributesOfItem(atPath: temporary.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let bytes = attributes[.size] as? NSNumber, bytes.int64Value > 0 else {
            throw CocoaError(.fileWriteUnknown)
        }
        return try publish(temporary)
    }

    fileprivate static func replace(_ temporary: URL, destination: URL) throws {
        // Both files live on the same filesystem. Never unlink the previous
        // snapshot before the new one can take its place.
        guard rename(temporary.path, destination.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    struct Recovery: Identifiable {
        let url: URL
        let date: Date
        let bytes: Int64
        var id: URL { url }
    }

    static func recoveries(beside destination: URL) throws -> [Recovery] {
        let folder = destination.deletingLastPathComponent()
        let files = FileManager.default
        guard files.fileExists(atPath: folder.path) else { return [] }
        let entries = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return entries.compactMap { url -> Recovery? in
            guard url.pathExtension == "3mf", url.lastPathComponent.hasPrefix("recovery-"),
                  UUID(uuidString: String(url.deletingPathExtension().lastPathComponent.dropFirst(9))) != nil,
                  let attrs = try? files.attributesOfItem(atPath: url.path),
                  attrs[.type] as? FileAttributeType == .typeRegular,
                  let modified = attrs[.modificationDate] as? Date,
                  let size = attrs[.size] as? NSNumber else { return nil }
            return Recovery(url: url, date: modified, bytes: size.int64Value)
        }.sorted { $0.date > $1.date }
    }

    /// Keep the original file if restoring fails, without trying it automatically on every launch.
    static func retainFailedRestore(_ url: URL) throws {
        let recovery = url.deletingLastPathComponent()
            .appendingPathComponent("recovery-\(UUID().uuidString).3mf")
        try FileManager.default.moveItem(at: url, to: recovery)
    }
}

#if os(iOS)
import OrcaBridge
import SwiftUI

extension SessionArchive.Recovery: FilesCopySource {}

struct SessionRecoverySection: View {
    @State private var copies: [SessionArchive.Recovery] = []
    @State private var selected: SessionArchive.Recovery?
    @State private var message: String?
    @State private var loading = true

    var body: some View {
        if loading {
            ProgressView("Checking session backups…")
                .task {
                    defer { loading = false }
                    do {
                        copies = try SessionArchive.recoveries(beside: EnginePaths.autosaveURL())
                    } catch {
                        message = "Could not list session backups."
                    }
                }
        } else if !copies.isEmpty || message != nil {
            Section {
                ForEach(copies) { copy in
                    Button {
                        selected = copy
                    } label: {
                        VStack(alignment: .leading) {
                            Label(copy.date.formatted(date: .abbreviated, time: .standard),
                                  systemImage: "square.and.arrow.up")
                            Text("\(copy.bytes) bytes · Save a copy…").font(.caption)
                        }
                        .frame(minHeight: 44)
                    }
                }
                if let message { Text(message) }
            } header: {
                Text("Session recovery")
            } footer: {
                Text("These private 3MF snapshots failed to open and may be incomplete. Save a copy to On My iPad for inspection. The original stays in the app.")
            }
            .sheet(item: $selected) { copy in
                FilesCopyPicker(copy: copy) { accepted in
                    message = accepted ? "Files accepted the recovery copy." : nil
                    selected = nil
                }
            }
        }
    }
}

extension SceneSnapshot {
    var sceneRevision: SceneRevision {
        SceneRevision(document: documentID.rawValue, revision: revision.rawValue)
    }
}
#endif
