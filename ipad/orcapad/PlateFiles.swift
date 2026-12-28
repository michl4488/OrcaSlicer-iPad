// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca, 2026-12-28. See ../AUTHORS.md.
import Foundation

struct ToolpathOpen: Identifiable, Sendable {
    let id = UUID()
    let url: URL
    var source: PlateFileSource?
    var plate: Int?

    static func packaged(_ url: URL) -> Bool {
        url.lastPathComponent.lowercased().hasSuffix(".gcode.3mf")
    }

    static func accepts(_ url: URL) -> Bool {
        url.isFileURL && (packaged(url) || ["gcode", "g", "gco", "ngc"].contains(url.pathExtension.lowercased()))
    }
}

enum PlateReadError: Error, LocalizedError {
    case unsupported, tooLarge, corrupt, missing, storage

    var errorDescription: String? {
        switch self {
        case .unsupported: "Choose a local G-code or sliced .gcode.3mf file."
        case .tooLarge: "The archive or plate exceeds the preview limit. Try a smaller plate."
        case .corrupt: "The embedded toolpath is incomplete or its checksum does not match."
        case .missing: "No matching sliced plate found. Open model projects in Prepare."
        case .storage: "Could not read the file. Check local storage and Files access."
        }
    }
}

/// Keep each file alive across asynchronous and queued reads. No archive member
/// name ever becomes a filesystem path. A new open cannot remove a previous read.
final class PlateFileSource: Identifiable, Sendable {
    struct Entry: Identifiable, Sendable {
        let id: Int
        let bytes: Int64
        var size: String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
    }

    let id = UUID()
    let file: URL
    let name: String
    let entries: [Entry]
    var packaged: Bool { !entries.isEmpty }

    init(_ url: URL, list: (URL) throws -> [Int64]) throws {
        guard ToolpathOpen.accepts(url) else { throw PlateReadError.unsupported }
        let archive = ToolpathOpen.packaged(url)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let files = FileManager.default
        let copy = root.appendingPathComponent(archive ? "source.gcode.3mf" : "source.gcode")
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        do {
            let info = try files.attributesOfItem(atPath: url.path)
            guard info[.type] as? FileAttributeType == .typeRegular,
                  let bytes = (info[.size] as? NSNumber)?.int64Value, bytes > 0 else { throw PlateReadError.storage }
            guard bytes <= (archive ? 2_147_483_648 : 536_870_912) else { throw PlateReadError.tooLarge }
            try Task.checkCancellation()
            try files.copyItem(at: url, to: copy)
            try Task.checkCancellation()
            let slots = archive ? try list(copy) : []
            entries = slots.enumerated().compactMap { index, size in
                size > 0 ? Entry(id: index + 1, bytes: size) : nil
            }
            if archive && entries.isEmpty { throw PlateReadError.missing }
            file = copy
            name = url.lastPathComponent
        } catch {
            try? files.removeItem(at: root)
            throw error
        }
    }

    deinit { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
}

final class OpenToolpath: Sendable {
    let source: PlateFileSource
    let plate: Int?
    let url: URL
    var title: String {
        if let plate { return "\(source.name) · Plate \(plate)" }
        return source.name
    }

    init(source: PlateFileSource, plate: Int?, extract: (URL, Int, URL) throws -> Void) throws {
        self.source = source
        self.plate = plate
        guard source.packaged else {
            guard plate == nil else { throw PlateReadError.missing }
            url = source.file
            return
        }
        guard let plate, let entry = source.entries.first(where: { $0.id == plate }) else {
            throw PlateReadError.missing
        }
        let path = source.file.deletingLastPathComponent()
            .appendingPathComponent("\(UUID().uuidString)-plate_\(plate).gcode")
        do {
            try extract(source.file, plate, path)
            try Task.checkCancellation()
            let info = try FileManager.default.attributesOfItem(atPath: path.path)
            guard (info[.size] as? NSNumber)?.int64Value == entry.bytes else { throw PlateReadError.corrupt }
            url = path
        } catch {
            try? FileManager.default.removeItem(at: path)
            throw error
        }
    }

    deinit {
        if plate != nil { try? FileManager.default.removeItem(at: url) }
    }
}

#if os(iOS)
import SwiftUI
import OrcaBridge

private extension ToolpathOpen {
    enum ResultFile: Sendable {
        case select(PlateFileSource)
        case ready(OpenToolpath)
    }

    func read() throws -> ResultFile {
        let input: PlateFileSource
        if let source {
            input = source
        } else {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            input = try PlateFileSource(url) { file in
                try EngineGcode.archivePlates(path: file.path, plate: 0, destination: "")
            }
        }
        if input.packaged && plate == nil && (input.entries.count > 1 || input.entries[0].bytes > 64 * 1024 * 1024) {
            return .select(input)
        }
        try Task.checkCancellation()
        return .ready(try OpenToolpath(source: input, plate: plate ?? input.entries.first?.id) { file, number, target in
            _ = try EngineGcode.archivePlates(path: file.path, plate: number, destination: target.path)
        })
    }
}

/// Shared picker for Preview and desktop comparison.
struct PlateFileLoader: ViewModifier {
    @Binding var request: ToolpathOpen?
    var generation: SlicePreviewKey? = nil
    let install: @MainActor (OpenToolpath) async -> Void
    @State private var choices: PlateFileSource?
    @State private var failure: String?

    func body(content: Content) -> some View {
        content
            .overlay {
                if request != nil {
                    VStack(spacing: 12) {
                        ProgressView("Opening toolpath…")
                        Button("Cancel") { request = nil }.frame(minHeight: 44)
                    }
                    .padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .onChange(of: generation) {
                request = nil
                choices = nil
            }
            .task(id: request?.id) {
                guard let pending = request else { return }
                choices = nil
                let worker = Task.detached(priority: .userInitiated) { try pending.read() }
                let result = await withTaskCancellationHandler {
                    await worker.result
                } onCancel: { worker.cancel() }
                guard !Task.isCancelled, request?.id == pending.id else { return }
                request = nil
                switch result {
                case .success(.select(let source)): choices = source
                case .success(.ready(let file)): await install(file)
                case .failure(let error):
                    failure = (error as? PlateReadError)?.localizedDescription ?? error.localizedDescription
                }
            }
            .sheet(item: $choices) { source in
                NavigationStack {
                    List {
                        Section {
                            ForEach(source.entries) { plate in
                                Button {
                                    choices = nil
                                    request = ToolpathOpen(url: source.file, source: source, plate: plate.id)
                                } label: {
                                    HStack {
                                        Label("Plate \(plate.id)", systemImage: "square.stack.3d.up")
                                        Spacer()
                                        Text(plate.size).foregroundStyle(.secondary)
                                    }.frame(minHeight: 44)
                                }
                            }
                        } header: {
                            Text(source.name)
                        } footer: {
                            Text("Only the selected toolpath is loaded. Large plates may exceed available memory.")
                        }
                    }
                    .navigationTitle("Choose plate")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choices = nil } }
                    }
                }
                .presentationDetents([.medium, .large])
            }
            .alert("Cannot open toolpath", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) { Button("OK") { failure = nil } } message: { Text(failure ?? "") }
    }
}

struct ExternalPlateBar: View {
    @Environment(AppEnvironment.self) private var environment
    let file: OpenToolpath

    var body: some View {
        HStack {
            Label(file.source.name, systemImage: "doc.text").lineLimit(1).truncationMode(.middle)
            Spacer()
            if let number = file.plate {
                Menu {
                    ForEach(file.source.entries) { plate in
                        Button {
                            environment.toolpathOpen = ToolpathOpen(url: file.source.file, source: file.source, plate: plate.id)
                        } label: {
                            Label("Plate \(plate.id) · \(plate.size)", systemImage: number == plate.id ? "checkmark" : "square")
                        }
                        .disabled(number == plate.id)
                    }
                } label: { Text("Plate \(number)").frame(minHeight: 44) }
                .disabled(file.source.entries.count < 2)
            }
            if let job = environment.slicing.lastOutcome?.jobID {
                Button("Last slice") {
                    environment.restoreSlicedPreview = SlicePreviewKey(job: job, explicitly: true)
                }.frame(minHeight: 44)
            }
        }
        .font(.subheadline)
        .padding(.horizontal)
        .background(.bar)
        .accessibilityIdentifier("preview.externalPlate")
    }
}
#endif
