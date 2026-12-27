// SPDX-License-Identifier: AGPL-3.0-only
// iPad Orca integration, 2026-12-26. See ../AUTHORS.md.

import Foundation

/// Only a single, current plate may leave the private preview directory.
/// Check the original warning list before any filtering for display.
struct GcodeExport: Identifiable {
    let id: UInt64
    let url: URL

    static func blocker(current: Bool, singlePlate: Bool, critical: Bool, bytes: Int64) -> String? {
        if critical { return "Export blocked by critical slicing warnings." }
        if !singlePlate { return "Slice one plate to export G-code." }
        if !current || bytes <= 0 { return "Slice the current plate again to export G-code." }
        return nil
    }

    /// One visible path component with one G-code extension.
    static func filename(_ input: String) -> String? {
        var base = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if base.lowercased().hasSuffix(".gcode") { base.removeLast(6) }
        base = base.trimmingCharacters(in: .whitespaces)
        let forbidden = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:"))
        guard !base.isEmpty, !base.hasPrefix("."), !base.hasSuffix("."),
              !base.lowercased().hasSuffix(".gcode"), base.rangeOfCharacter(from: forbidden) == nil,
              base.utf8.count <= 249 else { return nil }
        return base + ".gcode"
    }

    static func matchesReport(_ url: URL, bytes: Int64) -> Bool {
        guard bytes > 0, url.isFileURL,
              let info = try? FileManager.default.attributesOfItem(atPath: url.path),
              info[.type] as? FileAttributeType == .typeRegular,
              let size = info[.size] as? NSNumber else { return false }
        return size.int64Value == bytes
    }
}

/// Keep the private copy alive until the Files picker releases it.
final class GcodeCopy: Identifiable, Sendable {
    let url: URL
    private let folder: URL

    private init(url: URL, folder: URL) {
        self.url = url
        self.folder = folder
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    static func prepare(source: URL, name: String, bytes: Int64) throws -> GcodeCopy {
        let files = FileManager.default
        guard let filename = GcodeExport.filename(name),
              GcodeExport.matchesReport(source, bytes: bytes) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        let url = folder.appendingPathComponent(filename, isDirectory: false)
        let copy = GcodeCopy(url: url, folder: folder)
        try files.copyItem(at: source, to: url)
        guard try identical(source, url, bytes: bytes) else { throw CocoaError(.fileReadCorruptFile) }
        return copy
    }

    /// Bound memory independently of the size of the sliced plate.
    static func identical(_ source: URL, _ copy: URL, bytes: Int64) throws -> Bool {
        guard GcodeExport.matchesReport(source, bytes: bytes),
              GcodeExport.matchesReport(copy, bytes: bytes) else { return false }
        let original = try FileHandle(forReadingFrom: source)
        defer { try? original.close() }
        let duplicate = try FileHandle(forReadingFrom: copy)
        defer { try? duplicate.close() }
        var remaining = bytes
        while remaining > 0 {
            try Task.checkCancellation()
            let count = Int(min(remaining, 65536))
            guard let block = try original.read(upToCount: count), !block.isEmpty,
                  let other = try duplicate.read(upToCount: block.count), block == other else { return false }
            remaining -= Int64(block.count)
        }
        return GcodeExport.matchesReport(source, bytes: bytes) && GcodeExport.matchesReport(copy, bytes: bytes)
    }
}

#if os(iOS)
import OrcaBridge
import SwiftUI
import UIKit

extension AppEnvironment {
    func exportBlocker(for outcome: CompletedSlice) -> String? {
        GcodeExport.blocker(
            current: slicing.lastOutcome?.jobID == outcome.jobID && canPrintPlate &&
                slicing.lastFailure == nil && !document.isBusy && presets.isReady && !presets.isSelecting &&
                outcome.presetSelection != nil,
            singlePlate: outcome.plateIndex != nil,
            critical: outcome.result.warnings.contains { $0.level == .critical },
            bytes: outcome.result.gcodeBytes
        )
    }

    func exportGcode(_ outcome: CompletedSlice) async {
        await commitPendingEdits()
        guard gcodeExport == nil else { return }
        if let reason = exportBlocker(for: outcome) {
            status.report(.slice, reason)
            return
        }
        guard GcodeExport.matchesReport(outcome.outputURL, bytes: outcome.result.gcodeBytes) else {
            status.report(.slice, "G-code is missing or incomplete. Slice again.")
            return
        }
        gcodeExport = GcodeExport(id: outcome.jobID, url: outcome.outputURL)
    }
}

struct GcodeExportButton<Label: View>: View {
    @Environment(AppEnvironment.self) private var environment
    let outcome: CompletedSlice
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button {
            Task { await environment.exportGcode(outcome) }
        } label: {
            label()
        }
        .disabled(environment.exportBlocker(for: outcome) != nil)
        .accessibilityIdentifier("slice.exportGcode")
    }
}

struct GcodeExportReview: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let request: GcodeExport
    @State private var name: String
    @State private var preparing = false
    @State private var copy: GcodeCopy?
    @State private var failure: String?
    @State private var saved = false

    init(request: GcodeExport) {
        self.request = request
        _name = State(initialValue: request.url.deletingPathExtension().lastPathComponent)
    }

    private var current: CompletedSlice? {
        guard let result = environment.slicing.lastOutcome, result.jobID == request.id,
              result.outputURL == request.url else { return nil }
        return result
    }

    var body: some View {
        NavigationStack {
            Form {
                if let outcome = current {
                    review(outcome)
                    if let reason = environment.exportBlocker(for: outcome) {
                        Label(reason, systemImage: "exclamationmark.triangle")
                    }
                    if let failure { Text(failure).foregroundStyle(.red) }
                    Button {
                        guard !preparing, copy == nil else { return }
                        preparing = true
                        Task { await prepare(outcome) }
                    } label: {
                        if preparing { ProgressView("Checking copy…") }
                        else { Label("Save to Files…", systemImage: "folder") }
                    }
                    .disabled(preparing || copy != nil || environment.exportBlocker(for: outcome) != nil ||
                              GcodeExport.filename(name) == nil)
                    .accessibilityIdentifier("slice.saveCopy")
                } else {
                    Text("This slice is no longer available. Close this sheet and slice again.")
                }
            }
            .navigationTitle("Export G-code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(preparing)
                }
            }
        }
        .interactiveDismissDisabled(preparing)
        .sheet(item: $copy, onDismiss: {
            if saved {
                environment.status.report(.slice, "Files accepted the G-code copy.")
                dismiss()
            }
        }) { item in
            GcodeExportPicker(copy: item) { success in
                saved = success
                copy = nil
            }
        }
    }

    @ViewBuilder
    private func review(_ outcome: CompletedSlice) -> some View {
        Section("File") {
            TextField("File name", text: $name)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .disabled(preparing)
            if let filename = GcodeExport.filename(name) {
                LabeledContent("Copy", value: filename)
            } else {
                Text("Use a short, visible file name without path separators. The .gcode extension is added automatically.")
                    .foregroundStyle(.red)
            }
            LabeledContent("File size", value: "\(outcome.result.gcodeBytes) bytes")
            if let plate = outcome.plateIndex { LabeledContent("Plate", value: String(plate + 1)) }
            LabeledContent("Estimated print time", value: String(format: "%.1f min", outcome.result.timeEstimateSeconds / 60))
        }
        if let selection = outcome.presetSelection {
            Section("Slice presets") {
                LabeledContent("Printer", value: selection.machine)
                LabeledContent("Filament preset", value: selection.filament)
                LabeledContent("Process", value: selection.process)
            }
        }
        let list = SliceWarningsList(warnings: outcome.result.warnings)
        if !list.warnings.isEmpty {
            Section("Slicing warnings") { list }
        }
    }

    private func prepare(_ outcome: CompletedSlice) async {
        defer { preparing = false }
        failure = nil
        await environment.commitPendingEdits()
        guard current != nil, environment.exportBlocker(for: outcome) == nil else { return }
        let source = request.url
        let bytes = outcome.result.gcodeBytes
        let requestedName = name
        do {
            let item = try await Task.detached(priority: .userInitiated) {
                try GcodeCopy.prepare(source: source, name: requestedName, bytes: bytes)
            }.value
            guard !Task.isCancelled, current != nil, environment.exportBlocker(for: outcome) == nil,
                  environment.gcodeExport?.id == request.id else { return }
            copy = item
        } catch {
            failure = "Could not verify the G-code copy. Check available storage and slice again."
        }
    }
}

private struct GcodeExportPicker: UIViewControllerRepresentable {
    let copy: GcodeCopy
    let finish: (Bool) -> Void

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let owner: GcodeExportPicker
        init(_ owner: GcodeExportPicker) { self.owner = owner }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            owner.finish(!urls.isEmpty)
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            owner.finish(false)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let url = copy.url
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
}
#endif
