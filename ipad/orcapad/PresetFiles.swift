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

/// Inspect the declared files only. Inheritance and compatibility belong to OrcaSlicer.
struct VendorReview: Sendable, Equatable {
    enum Group: String, CaseIterable, Sendable {
        case models = "machine_model_list", printers = "machine_list"
        case filaments = "filament_list", processes = "process_list"

        var title: String {
            switch self {
            case .models: "Printer models"
            case .printers: "Printers"
            case .filaments: "Filaments"
            case .processes: "Processes"
            }
        }
    }

    struct Entry: Identifiable, Equatable, Sendable {
        let id: Int
        let group: Group
        let name: String
        let path: String
        let missing: Bool
    }

    enum Issue: LocalizedError {
        case invalid, empty, unsafe
        var errorDescription: String? {
            switch self {
            case .invalid: "Invalid vendor index. Check the JSON lists, names and sub_path fields."
            case .empty: "No printer models, printers, filaments or processes were listed."
            case .unsafe: "Choose an original vendor folder with relative file paths and no symbolic links."
            }
        }
    }

    let name: String
    let version: String?
    let entries: [Entry]
    let missing: Int
    private let manifest: Data

    init(index: URL, in folder: PresetBundleFolder) throws {
        let manager = FileManager.default
        func type(_ url: URL) -> FileAttributeType? {
            (try? manager.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
        }
        let base = index.deletingPathExtension()
        guard folder.indexes.contains(index), type(index) == .typeRegular,
              type(base) == .typeDirectory else { throw Issue.unsafe }
        let bytes = try Data(contentsOf: index)
        guard let json = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any] else {
            throw Issue.invalid
        }
        var records = [Entry]()
        var directories = Set<URL>()
        for group in Group.allCases {
            guard let list = json[group.rawValue] else { continue }
            guard let items = list as? [[String: Any]] else { throw Issue.invalid }
            for item in items {
                guard let label = item["name"] as? String, !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      let path = item["sub_path"] as? String else { throw Issue.invalid }
                let parts = path.split(separator: "/", omittingEmptySubsequences: false)
                guard !path.contains("\\"), !path.contains("\0"),
                      parts.allSatisfy({ !$0.isEmpty && $0 != ".." && $0 != "." }),
                      let file = parts.last else { throw Issue.unsafe }
                var parent = base
                var absent = false
                for part in parts.dropLast() {
                    parent.appendPathComponent(String(part), isDirectory: true)
                    if directories.contains(parent) { continue }
                    guard let kind = type(parent) else { absent = true; break }
                    guard kind == .typeDirectory else { throw Issue.unsafe }
                    directories.insert(parent)
                }
                if !absent {
                    let kind = type(parent.appendingPathComponent(String(file), isDirectory: false))
                    if let kind, kind != .typeRegular { throw Issue.unsafe }
                    absent = kind == nil
                }
                records.append(Entry(id: records.count, group: group, name: label, path: path, missing: absent))
            }
        }
        guard !records.isEmpty else { throw Issue.empty }
        manifest = bytes
        name = json["name"] as? String ?? base.lastPathComponent
        version = json["version"] as? String
        entries = records
        missing = records.filter(\.missing).count
    }

    func accepts(_ latest: VendorReview) -> Bool {
        missing == 0 && self == latest
    }
}


#if os(iOS)
import OrcaBridge
import SwiftUI
import UniformTypeIdentifiers

enum PresetFileKind: CaseIterable, Hashable {
    case desktop, preset, bundle, ini

    var label: String {
        switch self {
        case .desktop: "Import desktop presets…"
        case .preset: "Import preset…"
        case .bundle: "Import config bundle folder…"
        case .ini: "Import INI…"
        }
    }

    var types: [UTType] {
        switch self {
        case .desktop: [.json, .zip, UTType(importedAs: "io.github.michl4488.orca-printer", conformingTo: .zip),
                        UTType(importedAs: "io.github.michl4488.orca-filament", conformingTo: .zip)]
        case .preset: [.json]
        case .bundle: [.folder]
        case .ini: [UTType(filenameExtension: "ini", conformingTo: .data) ?? .plainText]
        }
    }
}

struct PresetImportCommands: View {
    @Environment(AppEnvironment.self) private var environment

    var body: some View {
        Button {
            Task {
                await environment.commitPendingEdits()
                environment.showSavedPresetSets = true
            }
        } label: {
            Label("Preset sets…", systemImage: "square.stack.3d.up")
        }
        .disabled(!environment.presets.isReady || environment.presets.isSelecting || environment.document.isBusy)
        .accessibilityIdentifier("presets.savedSets")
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
        Button {
            Task {
                await environment.commitPendingEdits()
                environment.showPrinterPackage = true
            }
        } label: {
            Label("Export printer package…", systemImage: "shippingbox")
        }
        .disabled(!environment.presets.isReady || environment.presets.isSelecting ||
                  environment.presets.isEngineBusy || environment.document.isBusy)
        if let package = environment.presets.lastPrinterPackage {
            ShareLink(item: package) {
                Label("Share printer package", systemImage: "square.and.arrow.up")
            }
        }
        if let exported = environment.presets.lastExportDirectory {
            ShareLink(item: exported) {
                Label("Share \(exported.lastPathComponent)", systemImage: "square.and.arrow.up.circle")
            }
        }
    }
}

private extension PresetBundleFolder {
    func inspect(_ index: URL) async -> Result<VendorReview, AppFailure> {
        let scoped = id.startAccessingSecurityScopedResource()
        defer { if scoped { id.stopAccessingSecurityScopedResource() } }
        return await BackgroundWork.run(operation: "review vendor index") {
            do {
                return try VendorReview(index: index, in: self)
            } catch {
                throw AppFailure.invariant(operation: "review vendor index", diagnostic: error.localizedDescription)
            }
        }
    }
}

private struct VendorReviewView: View {
    let bundle: PresetBundleFolder
    let index: URL
    let confirm: (VendorReview) -> Void
    @State private var review: VendorReview?
    @State private var issue: String?
    @State private var query = ""
    @State private var group: VendorReview.Group?
    @State private var missingOnly = false

    var body: some View {
        Group {
            if let review {
                contents(review)
            } else if let issue {
                ContentUnavailableView("Cannot review bundle", systemImage: "folder.badge.questionmark",
                                       description: Text(issue))
            } else {
                ProgressView("Checking profile files…")
            }
        }
        .navigationTitle(index.deletingPathExtension().lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: index) {
            let result = await bundle.inspect(index)
            guard !Task.isCancelled else { return }
            switch result {
            case .success(let value): review = value
            case .failure(let failure): issue = failure.plainText
            }
        }
    }

    private func contents(_ value: VendorReview) -> some View {
        let search = PresetQuery(query)
        let matches = value.entries.filter {
            (group == nil || group == $0.group) && (!missingOnly || $0.missing) &&
            search.matches(name: $0.name, vendor: $0.path)
        }
        return List {
            Section {
                LabeledContent("Vendor", value: value.name)
                if let version = value.version { LabeledContent("Version", value: version) }
                ForEach(VendorReview.Group.allCases, id: \.self) { kind in
                    LabeledContent(kind.title, value: String(value.entries.filter { $0.group == kind }.count))
                }
                if value.missing > 0 {
                    Label("\(value.missing) files unavailable. Restore them and reopen the folder.",
                          systemImage: "exclamationmark.triangle")
                    Toggle("Show unavailable only", isOn: $missingOnly)
                }
            } footer: {
                Text("Filters only change this preview. Import reads the entire vendor, including templates.")
            }
            Section {
                Picker("Category", selection: $group) {
                    Text("All").tag(nil as VendorReview.Group?)
                    ForEach(VendorReview.Group.allCases, id: \.self) { kind in
                        Text(kind.title).tag(Optional(kind))
                    }
                }
                ForEach(matches) { entry in
                    VStack(alignment: .leading) {
                        Text(entry.name)
                        Text(entry.path).font(.caption).foregroundStyle(.secondary)
                        if entry.missing { Label("Unavailable", systemImage: "exclamationmark.triangle") }
                    }
                }
            } header: { Text("\(matches.count) of \(value.entries.count) entries") }
        }
        .searchable(text: $query, prompt: "Name or relative path")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Import vendor") { confirm(value) }.disabled(value.missing > 0)
            }
        }
    }
}

private struct VendorChooser: View {
    let bundle: PresetBundleFolder
    let confirm: (URL, VendorReview) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        let filter = PresetQuery(query)
        NavigationStack {
            Group {
                if bundle.indexes.count == 1, let index = bundle.indexes.first {
                    review(index)
                } else {
                    List(bundle.indexes.filter {
                        filter.matches(name: $0.deletingPathExtension().lastPathComponent, vendor: "")
                    }, id: \.self) { index in
                        NavigationLink(value: index) {
                            Text(index.deletingPathExtension().lastPathComponent).frame(minHeight: 44)
                        }
                    }
                    .navigationTitle("Choose vendor")
                    .searchable(text: $query, prompt: "Vendor")
                    .navigationDestination(for: URL.self) { review($0) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }

    private func review(_ index: URL) -> some View {
        VendorReviewView(bundle: bundle, index: index) { confirm(index, $0) }
    }
}

/// Present from the app shell even when the Prepare sidebar is collapsed.
struct PresetFilePicker: ViewModifier {
    @Environment(AppEnvironment.self) private var environment
    @State private var folder: PresetBundleFolder?
    @State private var desktop: DesktopBatch?
    @State private var reading = false
    @State private var importError: String?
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
                          allowsMultipleSelection: app.presetFileKind == .desktop,
                          onCompletion: picked)
            .sheet(isPresented: $app.showPrinterPackage) { PrinterPackageReview(presets: app.presets) }
            .sheet(item: $desktop) { batch in DesktopImportView(batch: batch, presets: app.presets) }
            .overlay {
                if reading {
                    ProgressView("Reading profiles…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .disabled(reading)
            .alert("Cannot read desktop profiles", isPresented: Binding(
                get: { importError != nil }, set: { if !$0 { importError = nil } }
            )) { Button("OK") {} } message: { Text(importError ?? "") }
            .sheet(isPresented: $app.showSavedPresetSets) { SavedPresetSetsView() }
            .sheet(item: $folder) { bundle in
                VendorChooser(bundle: bundle) { index, reviewed in
                    folder = nil
                    Task { await importBundle(index, in: bundle, reviewed: reviewed) }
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

    private func picked(_ result: Result<[URL], any Error>) {
        switch result {
        case .failure(let error):
            environment.status.report(.presets, failure: AppFailure.wrap(error, operation: "choose preset file"))
        case .success(let urls):
            guard let url = urls.first else { return }
            if environment.presetFileKind == .desktop {
                guard !reading else { return }
                reading = true
                Task {
                    defer { reading = false }
                    switch await BackgroundWork.run(operation: "read desktop profiles", {
                        try DesktopBatch.read(urls)
                    }) {
                    case .success(let batch): desktop = batch
                    case .failure(let error): importError = error.plainText
                    }
                }
                return
            }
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
        case .desktop: return // Routed through the multi-file review above.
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
                folder = bundle
            case .failure(let failure):
                environment.status.report(.presets, failure: failure)
            }
        }
    }

    private func importBundle(_ index: URL, in bundle: PresetBundleFolder, reviewed: VendorReview) async {
        await environment.commitPendingEdits()
        let scoped = bundle.id.startAccessingSecurityScopedResource()
        defer { if scoped { bundle.id.stopAccessingSecurityScopedResource() } }
        switch await bundle.inspect(index) {
        case .failure(let failure):
            environment.status.report(.presets, failure: failure)
        case .success(let latest):
            guard reviewed.accepts(latest) else {
                environment.status.report(.presets, failure: .invariant(operation: "import vendor",
                    diagnostic: "The index or file availability changed. Reopen the folder to review it again."))
                return
            }
            await environment.presets.importBundle(at: index)
        }
    }
}
#endif
