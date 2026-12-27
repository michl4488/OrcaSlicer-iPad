// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (c) 2026 OrcaPad contributors
// iPad Orca adaptation, 2026-12-27. See ../AUTHORS.md.
import Foundation

/// OrcaSlicer opens Vendor.json and its sibling Vendor/ directory together.
/// Only enumerate the immediate pairs. The engine resolves all profile data.
struct PresetBundleFolder: Identifiable, Sendable {
    let id: URL
    let indexes: [URL]

    init(_ folder: URL) throws {
        #if os(iOS)
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        #endif
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey]
        let children = try FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        var directories = Set<String>()
        var files: [URL] = []
        for item in children {
            guard let values = try? item.resourceValues(forKeys: keys),
                  values.isSymbolicLink != true else { continue }
            if values.isDirectory == true {
                directories.insert(item.lastPathComponent)
            } else if values.isRegularFile == true && item.pathExtension == "json" {
                files.append(item)
            }
        }
        let matches = files.filter { directories.contains($0.deletingPathExtension().lastPathComponent) }
        guard !matches.isEmpty else { throw FolderError.missingPair }
        id = folder
        indexes = matches.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    enum FolderError: LocalizedError {
        case missingPair
        var errorDescription: String? {
            "Choose the folder containing both Vendor.json and the matching Vendor folder."
        }
    }
}

#if os(iOS)
import OrcaBridge
import SwiftUI
import UniformTypeIdentifiers

enum PresetFileKind: CaseIterable, Hashable {
    case preset, bundle, ini

    var label: String {
        switch self {
        case .preset: "Import preset…"
        case .bundle: "Import config bundle folder…"
        case .ini: "Import INI…"
        }
    }

    var types: [UTType] {
        switch self {
        case .preset: [.json]
        case .bundle: [.folder]
        case .ini: [UTType(filenameExtension: "ini", conformingTo: .data) ?? .plainText]
        }
    }
}

struct PresetImportCommands: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        ForEach(PresetFileKind.allCases, id: \.self) { kind in
            Button {
                environment.presetFileKind = kind
                environment.showPresetPicker = true
            } label: {
                Label(kind.label, systemImage: kind == .bundle ? "folder" : "square.and.arrow.down")
            }
            .disabled(!environment.presets.isReady || environment.presets.isSelecting ||
                      environment.document.isBusy)
        }
    }
}

struct PresetExportCommands: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Button {
            Task {
                await environment.commitPendingEdits()
                await environment.presets.exportCurrentConfigs()
            }
        } label: {
            Label("Export current presets…", systemImage: "square.and.arrow.up")
        }
        .disabled(!environment.presets.isReady || environment.presets.isSelecting ||
                  environment.document.isBusy)
        if let exported = environment.presets.lastExportDirectory {
            ShareLink(item: exported) {
                Label("Share \(exported.lastPathComponent)", systemImage: "square.and.arrow.up.circle")
            }
        }
    }
}

/// Present from the app shell even when the Prepare sidebar is collapsed.
struct PresetFilePicker: ViewModifier {
    @Environment(AppEnvironment.self) private var environment
    @State private var folder: PresetBundleFolder?
    @State private var pending: PendingImport?

    private struct PendingImport {
        let kind: PresetFileKind
        let url: URL
    }

    func body(content: Content) -> some View {
        @Bindable var app = environment
        content
            .fileImporter(isPresented: $app.showPresetPicker,
                          allowedContentTypes: app.presetFileKind.types,
                          onCompletion: picked)
            .sheet(item: $folder) { bundle in
                NavigationStack {
                    List(bundle.indexes, id: \.self) { index in
                        Button {
                            folder = nil
                            Task { await importBundle(index, in: bundle) }
                        } label: {
                            Text(index.deletingPathExtension().lastPathComponent)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                    }
                    .navigationTitle("Choose vendor")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { folder = nil }
                        }
                    }
                }
            }
            .alert("Unsaved preset changes", isPresented: Binding(
                get: { pending != nil }, set: { if !$0 { pending = nil } }
            ), presenting: pending) { request in
                Button("Cancel", role: .cancel) {}
                Button("Import", role: .destructive) { Task { await apply(request) } }
            } message: { request in
                Text("Importing \(request.url.lastPathComponent) may replace edited settings. Cancel to save them first.")
            }
    }

    private func picked(_ result: Result<URL, any Error>) {
        switch result {
        case .failure(let error):
            environment.status.report(.presets, failure: AppFailure.wrap(error, operation: "choose preset file"))
        case .success(let url):
            let request = PendingImport(kind: environment.presetFileKind, url: url)
            Task {
                await environment.commitPendingEdits()
                if request.kind != .bundle && PresetKind.allCases.contains(where: {
                    !environment.presets.modifiedKeys(in: $0).isEmpty
                }) {
                    pending = request
                } else {
                    await apply(request)
                }
            }
        }
    }

    private func apply(_ request: PendingImport) async {
        switch request.kind {
        case .preset: await environment.presets.importPreset(at: request.url)
        case .ini: await environment.presets.importLegacyIni(at: request.url)
        case .bundle:
            let url = request.url
            let result = await BackgroundWork.run(operation: "read config bundle folder") {
                do {
                    return try PresetBundleFolder(url)
                } catch {
                    throw AppFailure.invariant(operation: "read config bundle folder",
                                               diagnostic: error.localizedDescription)
                }
            }
            switch result {
            case .success(let bundle):
                if bundle.indexes.count == 1, let index = bundle.indexes.first {
                    await importBundle(index, in: bundle)
                } else {
                    folder = bundle
                }
            case .failure(let failure):
                environment.status.report(.presets, failure: failure)
            }
        }
    }

    private func importBundle(_ index: URL, in bundle: PresetBundleFolder) async {
        let scoped = bundle.id.startAccessingSecurityScopedResource()
        defer { if scoped { bundle.id.stopAccessingSecurityScopedResource() } }
        await environment.presets.importBundle(at: index)
    }
}
#endif
